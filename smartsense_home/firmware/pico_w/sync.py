"""HTTPS sync with the My Home Supabase device_sync function.

The device key is sent in the JSON body over TLS. The anon key is the public
Supabase key and is sent in the request headers. Wi-Fi credentials never go
into the JSON body.
"""

import json

try:
    import urequests as requests
except ImportError:
    try:
        import requests
    except ImportError:
        requests = None


class SyncError(Exception):
    pass


def post_rpc(url, anon_key, payload):
    if requests is None:
        raise SyncError("urequests is not installed. On the Pico, run: import mip; mip.install('urequests')")
    if not anon_key:
        raise SyncError("SUPABASE_ANON_KEY is empty")
    response = None
    try:
        response = requests.post(
            url,
            json=payload,
            headers={
                "apikey": anon_key,
                "Authorization": "Bearer " + anon_key,
                "Content-Type": "application/json",
            },
        )
        status = response.status_code
        text = response.text
    except Exception as exc:
        raise SyncError(str(exc))
    finally:
        if response is not None:
            try:
                response.close()
            except Exception:
                pass
    if status != 200:
        raise SyncError("sync http %s" % status)
    try:
        data = json.loads(text)
    except Exception as exc:
        raise SyncError("sync response was not JSON: %s" % exc)
    if not data.get("ok"):
        raise SyncError("sync rejected")
    return data


def post_sync(url, device_key, anon_key, body):
    return post_rpc(url, anon_key, {"p_device_key": device_key, "p_payload": body})


def post_commands(url, device_key, anon_key, home_id, device_id):
    return post_rpc(
        url,
        anon_key,
        {"p_device_key": device_key, "p_home": home_id, "p_device": device_id},
    )


