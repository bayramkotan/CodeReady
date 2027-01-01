import { useEffect, useRef, useState } from "react";

const count = (plan) => plan.reduce((n, s) => n + s.keys.length, 0);

/** The command that does the same in a terminal. */
function commandFor(plan, hosts, windows) {
  return [["install", plan.install], ["uninstall", plan.uninstall]].flatMap(([action, steps]) => steps.map(({ id, keys }) => {
    const h = id && hosts.find((x) => x.label === id);
    const remote = h ? ` --remote ${h.user ? `${h.user}@` : ""}${h.host}${h.port !== 22 ? ` --remote-port ${h.port}` : ""}` : "";
    return `${windows ? ".\\codeready.ps1" : "./codeready.sh"}${remote} --${action} ${keys.join(" ")}`;
  })).join("\n");
}

function Output({ lines }) {
  const box = useRef(null);
  const follow = useRef(true);
  useEffect(() => { if (follow.current && box.current) box.current.scrollTop = box.current.scrollHeight; }, [lines]);
  return <pre ref={box} className="output" tabIndex={0} onScroll={(e) => { const b = e.currentTarget; follow.current = b.scrollHeight - b.scrollTop - b.clientHeight < 30; }}>{lines.join("\n")}</pre>;
}

export default function Activity({ t, job, nameOf, plan, scans, hosts, windows, onInstall, onRemove, onClear, onRetry, onClose }) {
  const [open, setOpen] = useState(false);
  const [copied, setCopied] = useState(false);
  const adding = count(plan.install), removing = count(plan.uninstall);

  if (job && (!job.done || !(adding || removing))) {
    const number = (r) => job.results.filter((x) => x.result === r).length;
    const fails = job.results.filter((r) => r.result === "fail");
    const where = job.many || job.machine ? ` ${t("on", { m: nameOf(job.machine) })}` : "";
    const step = Math.min(job.results.length + 1, job.total);
    const verb = job.action === "install" ? "Install" : "Remove";
    const line = !job.done
      ? job.stopping ? t("stopping") : job.now ? t(job.action === "install" ? "installing" : "removing", job.names[job.now] || job.now, step, job.total) + where : t("starting")
      : [number("ok") && t(`done${verb}`, number("ok")), number("skip") && t("doneSkip", number("skip")), fails.length && t("doneFail", fails.length), job.stopping && t("doneStopped")].filter(Boolean).join(". ") + ".";
    return (
      <div className={`bar job${job.done ? " done" : ""}`} role="status">
        {!job.done && <progress max={job.total} value={job.results.length} aria-label={line} />}
        <div className="row">
          <div className="what"><b>{line}</b>{job.done && job.action === "install" && number("ok") > 0 && !fails.length && <small>{t("newTerminal")}</small>}</div>
          <button className="btn" onClick={() => setOpen(!open)} aria-expanded={open}>{t(open ? "hideOutput" : "showOutput")}</button>
          {!job.done && <button className="btn" disabled={job.stopping} onClick={job.stop}>{t("stop")}</button>}
          {job.done && fails.length > 0 && <button className="btn" onClick={onRetry}>{t("retry")}</button>}
          {job.done && <button className="btn main" onClick={onClose}>{t("close")}</button>}
        </div>
        {fails.length > 0 && <ul className="fails">{fails.map((f, n) => <li key={n}><b>{job.names[f.key] || f.key}{job.many && ` ${t("on", { m: nameOf(f.machine) })}`}</b> {f.why}</li>)}</ul>}
        {open && <Output lines={job.lines} />}
      </div>
    );
  }
  if (!adding && !removing) return null;

  const names = (steps) => steps.map(({ id, keys }) => {
    const items = scans[id]?.data?.items || [];
    const list = keys.map((k) => { const [key, v] = k.split("@"); return `${items.find((i) => i.key === key)?.name || key}${v ? ` ${v}` : ""}`; }).join(", ");
    return steps.length > 1 || id ? `${nameOf(id)}: ${list}` : list;
  }).join("; ");
  const command = commandFor(plan, hosts, windows);
  const copy = async () => { try { await navigator.clipboard.writeText(command); setCopied(true); setTimeout(() => setCopied(false), 2000); } catch { /* not allowed here */ } };

  return (
    <div className="bar">
      <div className="row">
        <div className="what">
          {adding > 0 && <span><b>{t("toInstall")}</b> {names(plan.install)}</span>}
          {removing > 0 && <span><b>{t("toRemove")}</b> {names(plan.uninstall)}</span>}
          <code title={command}>{command}</code>
        </div>
        <div className="acts">
        <button className="btn" onClick={copy}>{t(copied ? "copied" : "copyCommand")}</button>
        <button className="btn" onClick={onClear}>{t("clear")}</button>
        {removing > 0 && <button className="btn danger" onClick={onRemove}>{t("remove", removing)}</button>}
        {adding > 0 && <button className="btn main" onClick={onInstall}>{t("install", adding)}</button>}
        </div>
      </div>
    </div>
  );
}
