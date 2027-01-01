import { useDeferredValue, useEffect, useMemo, useRef, useState } from "react";
import { Tick } from "./icons";

export const CATEGORIES = ["language", "ide", "framework", "tool", "cloud"];

export const fold = (s) => s.toLocaleLowerCase("tr").normalize("NFD").replace(/[\u0300-\u036f]/g, "").replace(/ı/g, "i");

function Item({ item, t, about, version, versions, on, onPick, busy }) {
  return (
    <li className={`item${item.installed ? " have" : ""}${on ? " picked" : ""}`}>
      <label>
        <input type="checkbox" checked={on} disabled={busy} onChange={(e) => onPick(item.key, e.target.checked)} />
        <span className="box">{(item.installed || on) && <Tick />}</span>
        <span className="name">{item.name}</span>
        <span className="lead" />
        {!(on && versions && !item.installed) && <span className="state">{item.installed ? item.version || t("installedWord") : ""}</span>}
        <span className="desc">{about(item)}</span>
      </label>
      {on && versions && !item.installed && (
        <select value={version} aria-label={t("versionFor", { n: item.name })} disabled={busy} onChange={(e) => onPick(item.key, true, e.target.value)}>
          <option value="">{t("recommended")}</option>
          {versions.map((v) => <option key={v} value={v}>{v}</option>)}
        </select>
      )}
    </li>
  );
}

export default function Checklist({ t, about, data, versions, picked, pick, busy }) {
  const [text, setText] = useState("");
  const [category, setCategory] = useState("all");
  const [show, setShow] = useState("all");
  const field = useRef(null);
  const q = fold(useDeferredValue(text).trim());

  // "/" jumps to the search field, as on many developer sites
  useEffect(() => {
    const onKey = (e) => {
      if (e.key === "/" && !/INPUT|SELECT|TEXTAREA/.test(document.activeElement?.tagName) && !document.querySelector("dialog[open]")) { e.preventDefault(); field.current?.focus(); }
    };
    addEventListener("keydown", onKey);
    return () => removeEventListener("keydown", onKey);
  }, []);

  const groups = useMemo(() => CATEGORIES.map((c) => {
    const all = data.items.filter((i) => i.category === c);
    const items = all.filter((i) => (show === "all" || (show === "installed") === i.installed) && (!q || fold(`${i.name} ${i.key} ${i.desc} ${about(i)}`).includes(q)));
    return { c, items, have: all.filter((i) => i.installed).length, total: all.length };
  }), [data, show, q, about]);
  const shown = groups.filter((g) => (q || category === "all" || g.c === category) && g.items.length);
  const needsFlatpak = data.items.find((i) => i.key === "flatpak" && !i.installed && !("flatpak" in picked));

  return (
    <div className="scroll">
      <div className="filters">
        <input ref={field} type="search" value={text} placeholder={t("search")} aria-label={t("search")} onChange={(e) => setText(e.target.value)} onKeyDown={(e) => e.key === "Escape" && setText("")} />
        <div className="chips" role="group">
          {["all", ...CATEGORIES].map((c) => <button key={c} aria-pressed={!q && category === c} onClick={() => { setCategory(c); setText(""); }}>{t(c)}</button>)}
        </div>
        <select value={show} aria-label={t("show")} onChange={(e) => setShow(e.target.value)}>
          <option value="all">{t("showAll")}</option><option value="missing">{t("showMissing")}</option><option value="installed">{t("showInstalled")}</option>
        </select>
      </div>

      {data.sudo === "missing" && <p className="hint">{t("noSudo")}</p>}
      {needsFlatpak && !q && (category === "all" || category === "ide") && (
        <p className="hint">{t("noFlatpak")} <button className="link" onClick={() => pick("flatpak", true)}>{t("selectFlatpak")}</button></p>
      )}

      {shown.map(({ c, items, have, total }) => (
        <section key={c} className="sheet">
          <h2>{t(c)}<span>{t("ofCount", have, total)}</span></h2>
          <ul>{items.map((i) => <Item key={i.key} item={i} t={t} about={about} versions={versions[i.key]} version={picked[i.key] || ""} on={i.key in picked} onPick={pick} busy={busy} />)}</ul>
        </section>
      ))}
      {!shown.length && (
        <div className="message"><p>{q ? t("noMatch", { q: text.trim() }) : t("noneHere")}</p>
          <button className="btn" onClick={() => { setText(""); setShow("all"); setCategory("all"); }}>{t("clearFilter")}</button></div>
      )}
    </div>
  );
}
