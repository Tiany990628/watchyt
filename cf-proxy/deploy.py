#!/usr/bin/env python3
"""Deploy Mongle site dir to Pages in advanced mode: _worker.js goes up as a
_worker.bundle (inner multipart: metadata + module), matching wrangler, so
/api/* + /media/* keep routing to the BACKEND service binding.
Usage: deploy_mongle.py <branch>"""
import json, sys, mimetypes, base64, uuid, urllib.request
sys.path.insert(0, "/home/hatch/workspace/custom-connectors/custom.cf-pages-deploy/bin")
from deploy_pages import api_call, collect, file_hash, API, CONN, HOSTS, NoRedirect
sys.path.insert(0, "/opt/muse/skills/custom-connector-setup/bin")
from dynamic_credentials import add_surrogate_to_request, read_json_response

ROOT = "/home/hatch/workspace/watchyt/cf-proxy/site"
ACCT = "47c357129497f6545317163eadb46441"
import sys as _s
PROJECT = _s.argv[2] if len(_s.argv) > 2 else "waitai"
branch = sys.argv[1] if len(sys.argv)>1 else "main"

def multipart(parts):
    """parts: (name, filename_or_None, content_bytes, content_type)"""
    boundary = "----cfdeploy" + uuid.uuid4().hex
    out = []
    for name, filename, content, ctype in parts:
        out.append(("--" + boundary + "\r\n").encode())
        disp = f'Content-Disposition: form-data; name="{name}"'
        if filename:
            disp += f'; filename="{filename}"'
        out.append((disp + "\r\n").encode())
        out.append((f"Content-Type: {ctype}\r\n\r\n").encode())
        out.append(content); out.append(b"\r\n")
    out.append(("--" + boundary + "--\r\n").encode())
    return b"".join(out), "multipart/form-data; boundary=" + boundary

files = collect(ROOT)
worker = files.pop("/_worker.js")[0]
manifest = {rel: file_hash(c, ext) for rel, (c, ext) in files.items()}
print("assets:", len(manifest), "worker bytes:", len(worker))

tok = api_call("GET", f"/accounts/{ACCT}/pages/projects/{PROJECT}/upload-token")
jwt = tok["result"]["jwt"]
hashes = sorted(set(manifest.values()))
miss = api_call("POST", "/pages/assets/check-missing", {"hashes": hashes}, bearer=jwt)
missing = set(miss["result"])
print("missing:", len(missing), "of", len(hashes))
if missing:
    by_hash = {manifest[rel]: (rel, c, ext) for rel, (c, ext) in files.items()}
    payload = []
    for h in sorted(missing):
        rel, content, ext = by_hash[h]
        payload.append({"key": h, "value": base64.b64encode(content).decode(),
                        "metadata": {"contentType": mimetypes.guess_type(rel)[0] or "application/octet-stream"},
                        "base64": True})
    up = api_call("POST", "/pages/assets/upload", payload, bearer=jwt)
    print("upload:", json.dumps(up)[:200])
    api_call("POST", "/pages/assets/upsert-hashes", {"hashes": hashes}, bearer=jwt)

inner_body, inner_ctype = multipart([
    ("metadata", None, json.dumps({"main_module": "_worker.js"}).encode(), "application/json"),
    ("_worker.js", "_worker.js", worker, "application/javascript+module"),
])
body, ctype = multipart([
    ("manifest", None, json.dumps(manifest).encode(), "application/json"),
    ("branch", None, branch.encode(), "text/plain"),
    ("_worker.bundle", "_worker.bundle", inner_body, inner_ctype),
])
req = urllib.request.Request(
    f"{API}/accounts/{ACCT}/pages/projects/{PROJECT}/deployments",
    data=body, method="POST")
req.add_header("Content-Type", ctype)
add_surrogate_to_request(req, CONN, allowed_hosts=HOSTS)
with urllib.request.build_opener(NoRedirect()).open(req, timeout=300) as resp:
    dep = read_json_response(resp)
result = dep.get("result") or {}
print("deployment:", result.get("id"), result.get("url"), "env:", result.get("environment"),
      "branch:", branch, "uses_functions:", result.get("uses_functions"))
