import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { api, store } from "./api";
import { firstLanguage, languages, translator } from "./i18n";
import trDesc from "./desc.tr";
import Checklist from "./Checklist";
import Profiles from "./Profiles";
import Compare from "./Compare";
import Activity from "./Activity";
import { MachineDialog, RemoveDialog, SecretDialog } from "./Dialogs";
import { Chevron, Pencil, Plus } from "./icons";

const HERE = "";                     // the id of this computer; others use their label

/** Turns {go: "", python: "3.14"} into ["go", "python@3.14"]. */
const specs = (picked, items, installed) =>
  items.filter((i) => i.key in picked && i.installed === installed).map((i) => (picked[i.key] ? `${i.key}@${picked[i.key]}` : i.key));

export default function App() {
  const [lang, setLang] = useState(() => store.get("lang", firstLanguage()));
  const [theme, setTheme] = useState(() => store.get("theme", "system"));
  const t = useMemo(() => translator(lang), [lang]);

  const [info, setInfo] = useState(null);
  const [offline, setOffline] = useState(false);
  const [hosts, setHosts] = useState([]);
  const [current, setCurrent] = useState(HERE);
  const [view, setView] = useState("software");       // software, profiles, compare
  const [scans, setScans] = useState({});             // id -> {loading, error, data}
  const [picked, setPicked] = useState({});           // id -> {key: version}
  const [job, setJob] = useState(null);
  const [dialog, setDialog] = useState(null);
  const [notice, setNotice] = useState("");
  const secrets = useRef({});                         // id -> {ssh, sudo}; memory only
  const answer = useRef(null);

  useEffect(() => { document.documentElement.lang = lang; store.set("lang", lang); }, [lang]);
  useEffect(() => {
    if (theme === "system") delete document.documentElement.dataset.theme; else document.documentElement.dataset.theme = theme;
    store.set("theme", theme);
  }, [theme]);
  useEffect(() => { if (!notice) return; const id = setTimeout(() => setNotice(""), 6000); return () => clearTimeout(id); }, [notice]);

  const nameOf = useCallback((id) => id || t("thisComputer"), [t]);
  const target = (id, list = hosts) => (id === HERE ? {} : { host: list.find((h) => h.label === id), secret: secrets.current[id]?.ssh || "" });

  /** Opens the password window and waits for it. null means cancelled. */
  const askSecret = (props) => new Promise((resolve) => { answer.current = resolve; setDialog({ kind: "secret", ...props }); });
  const closeSecret = (value) => { setDialog(null); answer.current?.(value); answer.current = null; };

  const scan = useCallback(async (id, list = hosts) => {
    const host = list.find((h) => h.label === id);
    if (host?.auth === "password" && !secrets.current[id]?.ssh) {
      const value = await askSecret({ mode: "ssh", machine: id, auth: "password" });
      if (value === null) { setScans((s) => ({ ...s, [id]: { ...s[id], loading: false } })); return null; }
      secrets.current[id] = { ...secrets.current[id], ssh: value };
    }
    setScans((s) => ({ ...s, [id]: { ...s[id], loading: true, error: "" } }));
    try {
      const data = await api("scan", { target: target(id, list) });
      setScans((s) => ({ ...s, [id]: { loading: false, error: "", data } }));
      return data;
    } catch (e) {
      if (e.message === "offline") setOffline(true);
      // a wrong password must be asked for again, a right one not
      if (/sign-in refused/i.test(e.message) && secrets.current[id]) secrets.current[id].ssh = "";
      setScans((s) => ({ ...s, [id]: { ...s[id], loading: false, error: e.message } }));
      return null;
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [hosts]);

  useEffect(() => {
    api("info").then((i) => { setInfo(i); setHosts(i.hosts); scan(HERE); })
      .catch((e) => { setOffline(true); setNotice(e.message === "offline" ? "" : e.message); });
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const open = (id, next = view === "compare" ? "software" : view) => {
    setCurrent(id); setView(next);
    if (!scans[id]?.data && !scans[id]?.loading) scan(id);
  };

  const pick = (id, key, on, version = "") => setPicked((p) => {
    const mine = { ...p[id] };
    if (on) mine[key] = version; else delete mine[key];
    return { ...p, [id]: mine };
  });
  const pickMany = (id, keys) => setPicked((p) => ({ ...p, [id]: { ...p[id], ...Object.fromEntries(keys.map((k) => [k, p[id]?.[k] || ""])) } }));
  const clear = () => setPicked({});

  // ─── Running ──────────────────────────────────────────────────
  const plan = useMemo(() => {
    const out = { install: [], uninstall: [] };
    for (const id of Object.keys(picked)) {
      const items = scans[id]?.data?.items || [];
      const add = specs(picked[id], items, false), gone = specs(picked[id], items, true);
      if (add.length) out.install.push({ id, keys: add });
      if (gone.length) out.uninstall.push({ id, keys: gone });
    }
    return out;
  }, [picked, scans]);

  const run = async (action, steps) => {
    setDialog(null);
    // Ask for every password before the work starts, not in the middle of it
    for (const { id } of steps) {
      if (scans[id]?.data?.sudo === "password" && secrets.current[id]?.sudo === undefined) {
        const value = await askSecret({ mode: "sudo", machine: nameOf(id) });
        if (value === null) return;
        secrets.current[id] = { ...secrets.current[id], sudo: value };
      }
    }
    const names = {};
    for (const { id } of steps) for (const i of scans[id]?.data?.items || []) names[i.key] = i.name;
    const state = { action, total: steps.reduce((n, s) => n + s.keys.length, 0), names, results: [], lines: [], now: null, machine: steps[0].id, many: steps.length > 1, done: false, stopping: false };
    const show = () => setJob({ ...state, results: [...state.results], lines: state.lines });
    state.stop = async () => { state.stopping = true; show(); if (state.id) await api("job_stop", { id: state.id }).catch(() => {}); };
    show(); setPicked({});

    for (const { id, keys } of steps) {
      if (state.stopping) break;
      state.machine = id; state.now = null;
      let again = true;
      while (again) {
        again = false;
        try {
          state.id = await api("job_start", { target: target(id), action, keys, sudo: secrets.current[id]?.sudo || "" });
          let from = 0, done = false, finished = new Set();
          while (!done) {
            const p = await api("job_poll", { id: state.id, from });
            from = p.next; done = p.done && p.lines.length === 0;
            for (const line of p.lines) {
              const m = line.match(/^@@ (\w+) ?(\S*) ?(.*)$/);
              if (!m) { state.lines = [...state.lines.slice(-4000), line]; continue; }
              const [, what, key, why] = m;
              if (what === "start") state.now = key;
              else if (what === "ok" || what === "skip" || what === "fail") {
                finished.add(key); state.now = null;
                state.results.push({ machine: id, key, result: what, why });
              } else if (what === "badsudo") again = true;
              else if (what === "error") state.error = `${key} ${why}`;
            }
            show();
            if (!done) await new Promise((r) => setTimeout(r, p.lines.length ? 120 : 350));
          }
          if (again) {
            const value = await askSecret({ mode: "sudo", machine: nameOf(id), wrong: true });
            if (value === null) { again = false; state.stopping = true; delete secrets.current[id].sudo; }
            else secrets.current[id].sudo = value;
          } else if (!state.stopping) {
            // whatever was not reported did not happen
            for (const spec of keys) {
              const key = spec.split("@")[0];
              if (!finished.has(key)) state.results.push({ machine: id, key, result: "fail", why: state.error || t("connectionLost") });
            }
          }
        } catch (e) {
          for (const spec of keys) state.results.push({ machine: id, key: spec.split("@")[0], result: "fail", why: e.message });
        }
      }
      scan(id);
    }
    state.now = null; state.id = null; state.done = true; show();
  };

  const retry = () => {
    const steps = [];
    for (const r of job.results.filter((r) => r.result === "fail")) {
      const s = steps.find((s) => s.id === r.machine);
      if (s) s.keys.push(r.key); else steps.push({ id: r.machine, keys: [r.key] });
    }
    run(job.action, steps);
  };

  // ─── Machines ─────────────────────────────────────────────────
  const saveMachine = async (host, previous) => {
    const list = await api("host_save", { host, previous });
    setHosts(list);
    const label = host.label.trim() || host.host;
    delete secrets.current[previous]; delete secrets.current[label];
    setScans((s) => { const n = { ...s }; delete n[previous]; delete n[label]; return n; });
    setPicked((p) => { const n = { ...p }; delete n[previous]; return n; });
    setDialog(null); setCurrent(label); setView("software");
    scan(label, list);
  };
  const forgetMachine = async (label) => {
    setHosts(await api("host_delete", { label }));
    delete secrets.current[label];
    setScans((s) => { const n = { ...s }; delete n[label]; return n; });
    setPicked((p) => { const n = { ...p }; delete n[label]; return n; });
    setDialog(null); setCurrent(HERE); setView("software");
  };

  const createShortcut = async () => {
    try { const r = await api("shortcut"); setNotice(t({ "desktop-and-menu": "shortcutBoth", menu: "shortcutMenu", desktop: "shortcutDesktop" }[r])); }
    catch (e) { setNotice(e.message); }
  };

  const state = scans[current] || {};
  const data = state.data;
  const busy = job && !job.done;
  const machines = [HERE, ...hosts.map((h) => h.label)];

  return (
    <div className="app">
      <nav className="rail">
        <div className="brand"><img src="/icon.svg" alt="" width="30" height="30" /><span>CodeReady</span></div>
        <div className="machines">
          {machines.map((id) => {
            const s = scans[id] || {};
            const on = view !== "compare" && id === current;
            return (
              <div key={id} className={`machine${on ? " on" : ""}`}>
                <button className="go" aria-current={on ? "page" : undefined} onClick={() => open(id)}>
                  <b>{nameOf(id)}</b>
                  <small>{s.loading ? t("scanning") : s.error ? t("scanFailed") : s.data ? `${t("ofCount", s.data.installed_count, s.data.total)} ${t("installedWord")}` : t("notScanned")}</small>
                </button>
                {id !== HERE && <button className="icon" title={t("edit")} aria-label={`${t("edit")}: ${id}`} onClick={() => setDialog({ kind: "machine", host: hosts.find((h) => h.label === id) })}><Pencil /></button>}
              </div>
            );
          })}
          <button className="quiet" onClick={() => setDialog({ kind: "machine" })}><Plus />{t("addMachine")}</button>
          {hosts.length > 0 && <button className={`quiet${view === "compare" ? " on" : ""}`} onClick={() => setView("compare")}><Chevron />{t("compare")}</button>}
        </div>
        <div className="settings">
          <button className="shortcut" onClick={createShortcut}>{t("shortcut")}</button>
          <label>{t("theme")}<select value={theme} onChange={(e) => setTheme(e.target.value)}>{["system", "light", "dark"].map((v) => <option key={v} value={v}>{t(v)}</option>)}</select></label>
          <label>{t("lang")}<select value={lang} onChange={(e) => setLang(e.target.value)}>{Object.entries(languages).map(([k, v]) => <option key={k} value={k}>{v}</option>)}</select></label>
          <small>{info?.version}</small>
        </div>
      </nav>

      <main>
        {offline ? <div className="message"><p>{t("offline")}</p></div> : view === "compare" ? (
          <Compare t={t} machines={machines} nameOf={nameOf} scans={scans} picked={picked} pick={pick} pickMany={pickMany} scan={scan} busy={busy} />
        ) : (
          <>
            <header className="top">
              <div>
                <h1>{nameOf(current)}</h1>
                <p>{state.loading ? t("scanning") : data ? `${data.system}. ${t("ready", data.installed_count, data.total)}` : ""}</p>
              </div>
              <div className="tabs" role="tablist">
                {["software", "profiles"].map((v) => <button key={v} role="tab" aria-selected={view === v} onClick={() => setView(v)}>{t(v)}</button>)}
              </div>
              <button className="btn" disabled={state.loading || busy} onClick={() => scan(current)}>{t("scanAgain")}</button>
            </header>
            {state.error && (
              <div className="message bad" role="alert">
                <b>{t("scanFailed")}</b>
                {state.error === "needs-bash" ? <><p>{t("needsBash")}</p><code>brew install bash</code></> : <p>{state.error}</p>}
                <button className="btn" onClick={() => scan(current)}>{t("tryAgain")}</button>
              </div>
            )}
            {!data && state.loading && <div className="waiting" aria-busy="true">{Array.from({ length: 18 }, (_, i) => <i key={i} />)}</div>}
            {data && view === "software" && <Checklist key={current} t={t} about={(i) => (lang === "tr" && trDesc[i.key]) || i.desc} data={data} versions={info?.versions || {}} picked={picked[current] || {}} pick={(k, on, v) => pick(current, k, on, v)} busy={busy} />}
            {data && view === "profiles" && <Profiles t={t} lang={lang} profiles={info?.profiles || []} items={data.items} onPick={(keys) => { pickMany(current, keys); setView("software"); }} busy={busy} />}
          </>
        )}
        <Activity t={t} job={job} nameOf={nameOf} plan={plan} scans={scans} windows={info?.os === "windows"} hosts={hosts}
          onInstall={() => run("install", plan.install)} onRemove={() => setDialog({ kind: "remove" })} onClear={clear} onRetry={retry} onClose={() => setJob(null)} />
      </main>

      {dialog?.kind === "secret" && <SecretDialog t={t} {...dialog} onDone={closeSecret} />}
      {dialog?.kind === "machine" && <MachineDialog t={t} host={dialog.host} user={info?.user} onSave={saveMachine} onForget={forgetMachine} onClose={() => setDialog(null)} />}
      {dialog?.kind === "remove" && <RemoveDialog t={t} plan={plan.uninstall} scans={scans} nameOf={nameOf} onYes={() => run("uninstall", plan.uninstall)} onClose={() => setDialog(null)} />}
      <div className="notice" role="status">{notice && <span>{notice}</span>}</div>
    </div>
  );
}
