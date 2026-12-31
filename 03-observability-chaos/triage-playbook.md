# Drill 03 — L2 to L7 Incident Triage Playbook

Structured diagnostic playbook for on-call engineers resolving alerts defined in `alerts.yml`. Organized bottom-up from physical interface health (L2/L3) to application gateway and DNS routing (L7).

---

## Layer 2 & 3: Host & Interface Health (CPU Saturation & Memory Pressure)

### 1. Check CPU Run-Queue Saturation (`HostCpuSaturationHigh`)
* **Symptom:** 1-minute load average exceeds 1.5× available CPU cores.
* **Commands:**
  ```bash
  # Check active CPU utilization and run-queue length
  uptime
  mpstat -P ALL 1 5
  
  # Find processes burning CPU
  top -b -n 1 -o %CPU | head -n 20
  ```
* **Triage & Resolution:**
  - If caused by unoptimized container workloads, inspect cgroups (`/sys/fs/cgroup/kubepods.slice/...`).
  - Verify Horizontal Pod Autoscalers (HPA) are responding or adjust node resource requests/limits.

### 2. Check Memory Pressure & OOM Events (`HostMemoryPressureCritical`, `PodContainerOOMKilled`)
* **Symptom:** Available memory < 10%; pods terminating due to `OOMKilled`.
* **Commands:**
  ```bash
  # Check free memory and swap
  free -m
  
  # Inspect kernel ring buffer for recent OOM kills
  dmesg -T | grep -i oom
  journalctl -k -g -i oom
  
  # Check Kubernetes pod termination reasons
  kubectl get pods -A | grep OOMKilled
  kubectl describe pod <pod-name> -n <namespace>
  ```
* **Triage & Resolution:**
  - Identify leaking application processes or missing container memory limits (`limits.memory`).
  - Scale replicas or vertical pod size immediately if limits are set too tight.

---

## Layer 4: Sockets & Routing (Network Faults)

### 3. Check Socket States & Connection Backlog
* **Commands:**
  ```bash
  # Check socket states (SYN-RECV, TIME-WAIT, listening backlogs)
  ss -s
  ss -tlnp
  
  # Check interface packet drops or errors
  ip -s link show eth0
  ```
* **Triage & Resolution:**
  - High dropped packets on interface indicate ring-buffer exhaustion or kernel filter drops (`tc`/`iptables`).
  - Examine conntrack table exhaustion if connection tracking limits are reached:
    ```bash
    sysctl net.netfilter.nf_conntrack_count
    sysctl net.netfilter.nf_conntrack_max
    ```

---

## Layer 7: Gateway Errors & DNS Failures (Ingress & CoreDNS)

### 4. Diagnose Ingress 502 / 504 Upstream Errors (`IngressUpstreamGatewayErrors`)
* **Symptom:** NGINX Ingress error ratio exceeds 2% over 5 minutes.
* **Distinction:**
  - **`502 Bad Gateway`**: NGINX successfully reached the upstream pod, but the connection was refused, closed prematurely, or returned invalid headers.
  - **`504 Gateway Timeout`**: NGINX received no response from the upstream pod within `proxy_read_timeout` (often caused by deadlocked DB transactions or slow blocking loops).
* **Commands:**
  ```bash
  # Tail live ingress access logs looking for 502/504 statuses
  kubectl logs -n ingress-nginx -l app.kubernetes.io/name=ingress-nginx --tail=100 | grep -E " 502 | 504 "
  
  # Test direct pod reachability bypassing ingress
  kubectl get endpoints <service-name> -n <namespace>
  kubectl exec -it <debug-pod> -- curl -I http://<pod-ip>:<port>/healthz
  ```
* **Triage & Resolution:**
  - If `502`: Check if upstream application pods are crashing, failing liveness probes, or listening on the wrong port.
  - If `504`: Check for thread pool exhaustion, database connection pool saturation, or heavy upstream computation holding connections open.

### 5. Diagnose CoreDNS Failures (`CoreDnsServfailSpike`)
* **Symptom:** CoreDNS returning `SERVFAIL` responses (>1/sec).
* **Commands:**
  ```bash
  # Check CoreDNS pod health and logs
  kubectl get pods -n kube-system -l k8s-app=kube-dns
  kubectl logs -n kube-system -l k8s-app=kube-dns --tail=100
  
  # Test cluster DNS resolution from a debug pod
  kubectl run tmp-dns --rm -it --image=alpine:3.18 -- nslookup kubernetes.default.svc.cluster.local
  ```
* **Triage & Resolution:**
  - Inspect upstream forwarder configuration in CoreDNS ConfigMap (`kube-dns`).
  - Verify network policies or firewall rules (`iptables`/`nftables`) are not blocking UDP/TCP port 53.
