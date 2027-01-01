import { useEffect, useRef, useState } from "react";

function Dialog({ onClose, children, label }) {
  const ref = useRef(null);
  useEffect(() => { const d = ref.current; d.showModal(); return () => d.close(); }, []);
  return <dialog ref={ref} aria-label={label} onCancel={(e) => { e.preventDefault(); onClose(); }}>{children}</dialog>;
}

export function SecretDialog({ t, mode, machine, wrong, onDone }) {
  const [value, setValue] = useState("");
  const title = mode === "ssh" ? t("sshTitle", { m: machine }) : t("sudoTitle");
  return (
    <Dialog label={title} onClose={() => onDone(null)}>
      <form onSubmit={(e) => { e.preventDefault(); onDone(value); }}>
        <h2>{title}</h2>
        {wrong && <p className="error" role="alert">{t("sudoWrong")}</p>}
        <label>{t("password")}<input type="password" value={value} autoFocus autoComplete="off" onChange={(e) => setValue(e.target.value)} /></label>
        <p className="note">{mode === "ssh" ? t("sshText") : t("sudoText", { m: machine })}</p>
        <footer>
          <button type="button" className="btn" onClick={() => onDone(null)}>{t("cancel")}</button>
          {mode === "sudo" && <button type="button" className="btn" onClick={() => onDone("")}>{t("skipSudo")}</button>}
          <button className="btn main" disabled={!value}>{t("go")}</button>
        </footer>
      </form>
    </Dialog>
  );
}

export function RemoveDialog({ t, plan, scans, nameOf, onYes, onClose }) {
  const n = plan.reduce((s, p) => s + p.keys.length, 0);
  return (
    <Dialog label={t("removeTitle", n)} onClose={onClose}>
      <form onSubmit={(e) => { e.preventDefault(); onYes(); }}>
        <h2>{t("removeTitle", n)}</h2>
        {plan.map(({ id, keys }) => <p key={id}>{(plan.length > 1 || id) && <b>{nameOf(id)}: </b>}{keys.map((k) => scans[id].data.items.find((i) => i.key === k.split("@")[0])?.name || k).join(", ")}</p>)}
        <p className="note">{t("removeNote")}</p>
        <footer><button type="button" className="btn" autoFocus onClick={onClose}>{t("cancel")}</button><button className="btn danger">{t("remove", n)}</button></footer>
      </form>
    </Dialog>
  );
}

const EMPTY = { label: "", host: "", user: "", port: 22, auth: "key", key: "~/.ssh/id_ed25519", jump: "", strict: false };

export function MachineDialog({ t, host, user, onSave, onForget, onClose }) {
  const [h, setH] = useState(host ? { ...EMPTY, ...host } : { ...EMPTY, user: user || "" });
  const [error, setError] = useState("");
  const set = (k) => (e) => setH({ ...h, [k]: e.target.type === "checkbox" ? e.target.checked : e.target.value });
  const title = t(host ? "machineEdit" : "machineNew");
  const submit = async (e) => {
    e.preventDefault(); setError("");
    try { await onSave({ ...h, host: h.host.trim(), user: h.user.trim(), jump: h.jump.trim(), port: Number(h.port) || 22, key: h.auth === "key" ? h.key.trim() : "" }, host?.label || ""); }
    catch (err) { setError(err.message); }
  };
  return (
    <Dialog label={title} onClose={onClose}>
      <form onSubmit={submit}>
        <h2>{title}</h2>
        {!host && <p className="note">{t("machineText")}</p>}
        <label>{t("hostName")}<input value={h.host} onChange={set("host")} required autoFocus spellCheck="false" autoCapitalize="off" /></label>
        <div className="two">
          <label>{t("userName")}<input value={h.user} onChange={set("user")} spellCheck="false" autoCapitalize="off" /></label>
          <label className="small">{t("port")}<input type="number" min="1" max="65535" value={h.port} onChange={set("port")} /></label>
        </div>
        <label>{t("name")}<input value={h.label} onChange={set("label")} placeholder={t("nameHint")} /></label>
        <fieldset><legend>{t("signIn")}</legend>
          <div className="seg">{[["key", "authKey"], ["agent", "authAgent"], ["password", "authPassword"]].map(([v, k]) => (
            <label key={v}><input type="radio" name="auth" value={v} checked={h.auth === v} onChange={set("auth")} /><span>{t(k)}</span></label>
          ))}</div></fieldset>
        {h.auth === "key" && <label>{t("keyFile")}<input value={h.key} onChange={set("key")} spellCheck="false" /></label>}
        <label>{t("jump")}<input value={h.jump} onChange={set("jump")} placeholder={t("jumpHint")} spellCheck="false" autoCapitalize="off" /></label>
        <label className="check"><input type="checkbox" checked={h.strict} onChange={set("strict")} />{t("strict")}</label>
        {error && <p className="error" role="alert">{error}</p>}
        <footer>
          {host && <button type="button" className="btn danger left" onClick={() => onForget(host.label)}>{t("forget")}</button>}
          <button type="button" className="btn" onClick={onClose}>{t("cancel")}</button>
          <button className="btn main">{t("save")}</button>
        </footer>
      </form>
    </Dialog>
  );
}
