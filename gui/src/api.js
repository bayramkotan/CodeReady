// One door to the backend, in the desktop app (Tauri) and in the browser.
const tauri = window.__TAURI__?.core;

// The --lan link carries a key behind the "#". Keep it for this tab only.
const fromLink = new URLSearchParams(location.hash.slice(1)).get("key");
let key = "";
try {
  if (fromLink) { sessionStorage.setItem("key", fromLink); history.replaceState(null, "", location.pathname); }
  key = fromLink || sessionStorage.getItem("key") || "";
} catch { key = fromLink || ""; }

export async function api(op, args = {}) {
  if (tauri) {
    try { return await tauri.invoke("api", { op, args }); }
    catch (e) { throw new Error(typeof e === "string" ? e : e?.message || String(e)); }
  }
  let res;
  try {
    res = await fetch(`/api/${op}`, {
      method: "POST",
      headers: { "Content-Type": "application/json", ...(key && { "X-CodeReady-Key": key }) },
      body: JSON.stringify(args),
    });
  } catch { throw new Error("offline"); }
  const data = await res.json().catch(() => null);
  if (!res.ok) throw new Error(data?.error || (res.status >= 500 ? "offline" : `HTTP ${res.status}`));
  return data;
}

export const store = {
  get(name, fallback) { try { return localStorage.getItem(`codeready-${name}`) ?? fallback; } catch { return fallback; } },
  set(name, value) { try { localStorage.setItem(`codeready-${name}`, value); } catch { /* private window */ } },
};
