# Azure DNS Forwarder Container

![Build](https://img.shields.io/github/actions/workflow/status/orbitcloud/azure-dns-forwarder/build.yml)
![Version](https://img.shields.io/github/v/release/orbitcloud/azure-dns-forwarder)
![Dependabot](https://badgen.net/github/dependabot/orbitcloud/azure-dns-forwarder)
![License](https://img.shields.io/github/license/orbitcloud/azure-dns-forwarder)

A lightweight, containerized DNS forwarder designed for use in Azure environments.
Enables DNS resolution for Private Link DNS zones and internal Azure resources
from external networks connected via VPN, ExpressRoute, or VNet Peering.

## Overview

- Lightweight/minimal Alpine & dnsmasq based container (`linux/amd64` and `linux/arm64`)
- Forwards DNS queries to Azure's internal DNS server (`168.63.129.16`)
- Ideal for P2S & S2S VPN, ExpressRoute, or other network peering scenarios when
Azure's DNS server is not reachable from external clients
- Deploy on Azure Kubernetes Service, or on Container Instances behind an internal
load balancer (see [Choosing where to run it](#choosing-where-to-run-it))

## Usage

### Published image

```text
ghcr.io/orbitcloud/azure-dns-forwarder:latest   # latest release
ghcr.io/orbitcloud/azure-dns-forwarder:1        # latest 1.x.x release
ghcr.io/orbitcloud/azure-dns-forwarder:1.1      # latest 1.1.x release
ghcr.io/orbitcloud/azure-dns-forwarder:1.1.0    # exact release
ghcr.io/orbitcloud/azure-dns-forwarder:edge     # current main branch, unreleased
```

The latest release is rebuilt every week, so `latest` and its major, minor and exact
version tags pick up Alpine security fixes without a new release.

### Configuration

| Environment variable | Default         | Description                                                      |
| -------------------- | --------------- | ---------------------------------------------------------------- |
| `DNS_UPSTREAM`       | `168.63.129.16` | Upstream DNS server(s), comma separated                          |
| `DNS_PORT`           | `53`            | Port to listen on (UDP and TCP), e.g. `5353` to run as non-root  |
| `DNS_CACHE_SIZE`     | `1000`          | Number of cached DNS records                                     |
| `DNS_LOG_QUERIES`    | `false`         | Log every query to stdout                                        |

Upstream servers can also be given as arguments (`docker run <image> 1.1.1.1`).
Arguments starting with `-` are passed on to `dnsmasq`, e.g.
`docker run <image> 168.63.129.16 --no-negcache`.

dnsmasq starts as root to bind the port and then drops to the `dnsmasq` user.
It also runs entirely unprivileged (any UID, no capabilities, read-only root
filesystem) when `DNS_PORT` is above 1024.

### Test locally

You can test the container locally by providing a public DNS server as an argument
which will be used as the upstream DNS server instead of Azure's internal DNS server.

```bash
# Run the DNS forwarder on port 8053
docker run -d -p 8053:53/udp -p 8053:53/tcp ghcr.io/orbitcloud/azure-dns-forwarder:latest 1.1.1.1

# Test the forwarder
dig @localhost -p 8053 microsoft.com
```

## Choosing where to run it

Clients are configured with the forwarder's IP address, so it needs a **fixed private
IP** that answers on **UDP and TCP port 53**. DNS clients (Windows, macOS, Linux, the
Azure VPN Client) send queries over UDP and only fall back to TCP for large answers.

| Platform                          | Fixed IP                    | UDP 53 | Verdict                                       |
| --------------------------------- | --------------------------- | ------ | --------------------------------------------- |
| Azure Kubernetes Service (AKS)    | Yes, internal load balancer | Yes    | Recommended                                   |
| Azure Container Instances (ACI)   | No, IP can change on restart | Yes   | Works behind an internal load balancer        |
| Azure Container Apps (ACA)        | Yes, environment IP          | **No** | Not usable: ingress is HTTP and TCP only     |
| Azure DNS Private Resolver        | Yes, inbound endpoint       | Yes    | Managed alternative to this container         |

- **Container Apps**: the internal environment has a stable IP, but ingress only
  supports HTTP and TCP. With no UDP, ordinary DNS clients get no answers.
- **Container Instances**: a container group in a VNet gets a private IP from its
  subnet. Azure does not support reserving it, and it can change when the group
  restarts or is redeployed. Put an internal Standard Load Balancer in front (its
  frontend IP is static) and update the backend address if the container IP changes.
- **Azure DNS Private Resolver**: if you'd rather not run anything yourself, its
  inbound endpoint does the same job as a managed service, at a higher price.

### Deploy on AKS

[`deploy/kubernetes.yaml`](deploy/kubernetes.yaml) runs two replicas behind an
internal load balancer with a fixed IP, serving UDP and TCP on port 53:

1. Set `service.beta.kubernetes.io/azure-load-balancer-ipv4` to a free IP in the
   node subnet (or set `azure-load-balancer-internal-subnet` to use another subnet in
   the cluster VNet).
2. Pin the image tag you want, then `kubectl apply -f deploy/kubernetes.yaml`.
3. Check that `kubectl -n dns-forwarder get svc dns-forwarder` shows your IP as
   `EXTERNAL-IP`, then test it from a VPN client with `nslookup <name> <ip>`.

The pods run unprivileged on port 5353; the Service exposes it as port 53.

### Deploy on Container Instances

1. Create a subnet delegated to `Microsoft.ContainerInstance/containerGroups`.
2. Deploy a container group with a private IP in that subnet that exposes port 53 on
   both UDP and TCP. `az container create --ports` takes a single protocol, so use
   a YAML file, ARM or Bicep for both.
3. Create an internal Standard Load Balancer with a static frontend IP, a TCP health
   probe on port 53, and load-balancing rules for UDP 53 and TCP 53. Add the
   container group's IP to its backend pool
   (`az network lb address-pool address add`).
4. Give clients the load balancer's frontend IP. If the container group's IP
   changes after a restart, update the backend pool address.

## Good to know

- The container exposes `dnsmasq` on port `53/udp` and `53/tcp`
- Your application runtime of choice should have a private subnet integration
to an Azure VNet which can reach Azure's internal DNS server (`168.63.129.16`)
- Make sure the private DNS zones you want to resolve are linked to the VNet
- The forwarder answers queries from any source address, including VPN and on-premises
ranges. Limit who can reach port 53 with a Network Security Group
- Requires configuring DNS server settings for downstream clients

## Configuring Azure VPN Client to use the DNS Forwarder

To configure the Azure VPN client to use the DNS forwarder, edit the `AzureVpnProfile.xml` file and add the `<dnsservers>` configuration under
the `<clientconfig>` section. Replace `[YOUR-INSTANCE-IP]` with the IP address of your deployed DNS forwarder instance.

```xml
<AzVpnProfile>
    ...
    <clientconfig>
        <dnsservers>
            <dnsserver>[YOUR-INSTANCE-IP]</dnsserver>
        </dnsservers>
    </clientconfig>
    ...
</AzVpnProfile>
```

## Development

```bash
docker build -t azure-dns-forwarder:test .
tests/smoke-test.sh azure-dns-forwarder:test
```

The smoke test queries the container through the host's own IP, so the queries come
from outside the container's subnet, the way VPN and on-premises clients reach it.

Releases are automated with [Release Please](https://github.com/googleapis/release-please):
commits on `main` follow [Conventional Commits](https://www.conventionalcommits.org/),
`feat` and `fix` commits open a release PR, and merging it tags the release and
publishes the image.

## Disclaimer

This project is not affiliated with Microsoft or Azure. Use at your own risk.
