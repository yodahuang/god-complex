# Reservoir

Reservoir is a Synology DS420+ in China. `homelab reservoir plan` and `homelab reservoir apply` use the DSM HTTPS API at `100.93.41.121:5001` over Tailscale. Home Manager decrypts `secrets/reservoir-dsm.age` for these commands. Set `RESERVOIR_DSM_ENV_FILE` to override the decrypted path. Reservoir has its own OpenTofu state.

Use `ssh reservoir` after activating the Home Manager configuration. On the Mac, the alias uses `~/.ssh/id_manjaro_ed25519` directly. Before activating, use `ssh -i ~/.ssh/id_manjaro_ed25519 -o IdentityAgent=none -o IdentitiesOnly=yes yanda-admin@100.93.41.121`.

## Chromecast with Google TV

The Chromecast is named Green Mirror (`green-mirror`) in the homelab inventory. After the `reservoir` SSH alias is active, run from the checkout:

```bash
homelab tv green-mirror deploy
homelab tv green-mirror status
```

`deploy` downloads the pinned Google Android SDK Platform-Tools release and checks its archive against the checksum from Google's SDK repository index. It extracts the Linux `adb` executable and uploads it over SSH. Reservoir runs `adb version` on the staged copy before replacing `~/.local/libexec/homelab/adb`. To update ADB, change the Platform-Tools version and checksum in `homelab/scripts/homelab` and run `deploy` again.

`status` runs ADB directly on Reservoir, discovers the TV's current IP and debugging port, and prints its hardware serial. It uses the SSH user's existing `~/.android` pairing keys across updates. The TV must have Wireless debugging enabled and trust that key. Set `HOMELAB_TV_SERIAL` to the hardware serial to select this TV if multiple Chromecast 4K devices respond.

If mDNS discovery is empty, wake the TV and open **Settings → System → Developer options → Wireless debugging**. Take the IP address and port from the main Wireless debugging screen and pass it as the final argument to `homelab tv green-mirror status`. The separate pairing dialog shows a different port.

## Import a subscription

Open [MetaCubeXD](https://metacubexd.int.yanda.rocks) from the home LAN or tailnet. [Reservoir DSM](https://reservoir.int.yanda.rocks) and MetaCubeXD are both listed under Misc on [the dashboard](https://my.int.yanda.rocks).

Go to **Profiles**, import the provider's Clash/Mihomo subscription URL, and activate it. Reservoir stores the subscription in the project's Docker volume. If the dashboard asks for a kernel endpoint, use `https://metacubexd.int.yanda.rocks/clash-api` and the `CLASH_SECRET` in `~/.config/mihomo/web.env` on Reservoir.

On a new browser, keep the prefilled URL on the connection screen. On the Mac, copy the API secret without displaying it:

```bash
ssh -i ~/.ssh/id_manjaro_ed25519 -o IdentityAgent=none -o IdentitiesOnly=yes \
  yanda-admin@100.93.41.121 \
  '. "$HOME/.config/mihomo/web.env" && printf "%s" "$CLASH_SECRET"' | pbcopy
```

Paste it into **Secret** and connect.

If Caddy is unavailable, open an SSH tunnel from the Mac and keep it running while using the dashboard.

```bash
ssh -N -L 18080:127.0.0.1:18080 -L 19090:127.0.0.1:19090 reservoir
```

Open [the local dashboard](http://127.0.0.1:18080) and set its kernel endpoint to `http://127.0.0.1:19090` with the same `CLASH_SECRET`.

Applications on Reservoir can use the proxy at `http://127.0.0.1:7890`. To use it from another Compose project, declare `reservoir-proxy` as an external network, attach the application to it, and point the client at `http://mihomo:7890` or `socks5h://mihomo:7890`. To accept traffic from the bridge, the active profile needs `allow-lan: true` and `bind-address: "*"`. Use a rule or proxy group that selects the intended upstream for the transfer destination.

### Download a file on Reservoir

Run either command on Reservoir with a URL the NAS is allowed to fetch. For files from your Mac, put the file at an HTTPS download URL you control and run the download on Reservoir. This lets Reservoir make the outbound connection through the selected upstream.

```bash
curl -fL --proxy http://127.0.0.1:7890 -o file 'https://example.com/file'
https_proxy=http://127.0.0.1:7890 wget -O file 'https://example.com/file'
```

The **Profiles** screen stores subscriptions. Only the active profile supplies the running configuration. Subscriptions with inline `proxies` and `rules` populate **Proxies** and **Rules**. The **Proxy Providers** view shows separately configured `proxy-providers`.

### DSM Package Center

OpenTofu sets DSM's outbound HTTP and HTTPS proxy to `127.0.0.1:7890`, with bypass for local addresses. Package Center, DSM Update and other services that honor DSM's proxy use Mihomo. Inbound Tailscale access uses the existing network routes.

The OpenTofu resource applies and verifies the setting when created or replaced. If someone changes it in Control Panel, reapply the desired setting with `homelab reservoir apply -replace=terraform_data.system_proxy`.

## Deployment files

The project pulls the MetaCubeXD server from `ghcr.dockerproxy.net` and verifies the AMD64 digest published by MetaCubeX. The image includes the Mihomo kernel. When upgrading, update both the tag and digest after verifying the digest with the publisher.

The Compose file reads `CONTROL_TOKEN` and `CLASH_SECRET` from `~/.config/mihomo/web.env` on Reservoir. They are independent random values. If recreating that file, give it mode `600`; generate each value with `openssl rand -hex 32`.
