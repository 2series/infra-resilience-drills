# Drill 03 — L2 to L7 Incident Triage Playbook

Structured diagnostic playbook for on-call engineers resolving alerts defined in `alerts.yml`. Organized bottom-up from physical interface and routing health (L2/L3) to application gateways, DNS resolution, and container failures (L7).

---

## Layer 2 & 3: Host, Interface, ARP & Routing Health

### 1. Check CPU Run-Queue Saturation (`HostCpuSaturationHigh`)
* **Symptom:** 1-minute load average exceeds 1.5× available CPU cores.
* **Commands:**
  ```bash
  uptime
  mpstat -P ALL 1 5
  top -b -n 1 -o %CPU | head -n 20
  ```
* **Triage & Resolution:** Inspect cgroups (`/sys/fs/cgroup/kubepods.slice/...`) and verify HPA scaling metrics or pod resource requests/limits.

### 2. Check Memory Pressure & OOM Events (`HostMemoryPressureCritical`, `PodContainerOOMKilled`)
* **Symptom:** Available memory < 10%; container termination due to `OOMKilled`.
* **Commands:**
  ```bash
  free -m
  
  # Inspect kernel ring buffer for OOM events (case-insensitive grep)
  journalctl -k | grep -i oom
  
  # Inspect specific pod termination state (check lastState for OOMKilled)
  kubectl describe pod <pod-name> -n <namespace>
  ```
* **Triage & Resolution:** Identify leaking processes, adjust container memory limits (`limits.memory`), or scale replica counts.

### 3. Check L2/L3 Neighbor & Route Reachability
* **Commands:**
  ```bash
  # Check ARP / neighbor table resolution
  ip neigh show
  
  # Trace exact route and gateway interface for a target IP
  ip route get 8.8.8.8
  ```
* **Triage & Resolution:** Stale ARP entries or dropped route tables indicate subnet isolation, gateway misconfiguration, or interface flapping.

---

## Layer 4: Sockets & Connection Tracking

### 4. Check Socket States & Connection Backlog
* **Commands:**
  ```bash
  # Check socket states (SYN-RECV, TIME-WAIT, listening backlogs)
  ss -s
  ss -tlnp
  
  # Check interface packet drops or errors
  ip -s link show eth0
  ```
* **Triage & Resolution:** High dropped packets indicate ring-buffer exhaustion. Check kernel conntrack limits if connection tracking table is filling up:
  ```bash
  sysctl net.netfilter.nf_conntrack_count
  sysctl net.netfilter.nf_conntrack_max
  ```

---

## Layer 7: Gateway Errors & DNS Failures (Ingress & CoreDNS)

### 5. Diagnose Ingress 502 / 504 Upstream Errors (`IngressUpstreamGatewayErrors`)
* **Symptom:** NGINX Ingress error ratio exceeds 2% over 5 minutes.
* **Distinction:**
  - **`502 Bad Gateway`**: NGINX received an invalid response from the upstream pod, or the upstream connection was prematurely closed/refused.
  - **`504 Gateway Timeout`**: NGINX timed out waiting for the upstream server to establish a connection or return a response within `proxy_read_timeout` (typically caused by locked DB transactions or thread pool starvation).
* **Commands:**
  ```bash
  # Inspect NGINX error logs to identify the failing phase
  kubectl logs -n ingress-nginx -l app.kubernetes.io/name=ingress-nginx --tail=100 | grep -E " 502 | 504 "
  
  # Test direct pod reachability bypassing ingress
  kubectl get endpoints <service-name> -n <namespace>
  kubectl exec -it <debug-pod> -- curl -I http://<pod-ip>:<port>/healthz
  ```
* **Triage & Resolution:**
  - If `502`: Verify upstream pods are running, passing liveness probes, and listening on the correct container port.
  - If `504`: Check for upstream deadlocks, blocked worker threads, or slow database queries blocking response serialization.

### 6. Diagnose CoreDNS Failures (`CoreDnsServfailSpike`)
* **Symptom:** CoreDNS returning `SERVFAIL` responses (>1/sec).
* **Commands:**
  ```bash
  kubectl get pods -n kube-system -l k8s-app=kube-dns
  kubectl logs -n kube-system -l k8s-app=kube-dns --tail=100
  
  # Test cluster DNS resolution from an ephemeral pod
  kubectl run tmp-dns --rm -it --image=alpine:3.18 -- nslookup kubernetes.default.svc.cluster.local
  ```
* **Triage & Resolution:** Inspect upstream forwarders in the CoreDNS ConfigMap and verify network policies or firewall rules (`iptables`/`nftables`) are not blocking UDP/TCP port 53.
