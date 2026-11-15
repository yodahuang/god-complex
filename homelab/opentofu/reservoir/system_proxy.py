#!/usr/bin/env python3
"""Apply DSM Control Panel's outbound proxy settings."""

import json
import os
import ssl
import sys
import urllib.parse
import urllib.request


class DsmError(Exception):
    pass


PROXY_API = "SYNO.Core.Network.Proxy"
PUBLIC_FIELDS = (
    "enable", "enable_auth", "enable_bypass", "enable_different_host",
    "http_host", "http_port", "https_host", "https_port",
)


def main():
    endpoint = os.environ["DSM_BASE_URL"] + "/webapi/entry.cgi"
    # Match the DSM provider: use the authenticated Tailscale path to DSM,
    # whose factory certificate does not match the tailnet address.
    opener = urllib.request.build_opener(
        urllib.request.ProxyHandler({}),
        urllib.request.HTTPSHandler(context=ssl._create_unverified_context()),
    )
    session = {}

    def request(api, method, version=1, **fields):
        query = urllib.parse.urlencode(session)
        url = endpoint + ("?" + query if query else "")
        form = urllib.parse.urlencode(dict(api=api, method=method, version=version, **fields))
        with opener.open(url, data=form.encode(), timeout=25) as response:
            result = json.load(response)
        if not result.get("success"):
            raise DsmError(f"{api}.{method} returned DSM error {result.get('error', {}).get('code')}")
        return result.get("data", {})

    login = request(
        "SYNO.API.Auth", "login", 7,
        account=os.environ["DSM_USERNAME"], passwd=os.environ["DSM_PASSWORD"],
        session="DSM", format="sid", enable_syno_token="yes",
    )
    session["_sid"] = login["sid"]
    if login.get("synotoken"):
        session["SynoToken"] = login["synotoken"]
    try:
        settings = request(PROXY_API, "get")
        if sys.argv[1:] == ["--check"]:
            print(json.dumps({key: settings[key] for key in PUBLIC_FIELDS}))
            return
        host = os.environ["DSM_PROXY_HOST"]
        port = os.environ["DSM_PROXY_PORT"]
        desired = {
            "enable": True,
            "enable_auth": False,
            "enable_bypass": True,
            "enable_different_host": False,
            "http_host": host,
            "http_port": port,
            "https_host": host,
            "https_port": port,
        }
        if any(settings.get(key) != value for key, value in desired.items()):
            request(PROXY_API, "set", **{key: json.dumps(value) for key, value in desired.items()})
        current = request(PROXY_API, "get")
        if any(current.get(key) != value for key, value in desired.items()):
            raise DsmError("DSM did not retain the requested outbound proxy settings")
    finally:
        try:
            request("SYNO.API.Auth", "logout", 7, session="DSM")
        except (DsmError, OSError, ValueError):
            pass


if __name__ == "__main__":
    try:
        main()
    except (DsmError, OSError, ValueError) as exc:
        sys.exit(str(exc))
