import { useMemo, useState } from "react";
import { CATEGORIES } from "./Checklist";
import { Tick } from "./icons";

export default function Compare({ t, machines, nameOf, scans, picked, pick, pickMany, scan, busy }) {
  const [onlyDiff, setOnlyDiff] = useState(true);
  const ready = machines.filter((id) => scans[id]?.data);
  const waiting = machines.filter((id) => !scans[id]?.data);

  const groups = useMemo(() => {
    const rows = new Map();
    for (const id of ready) for (const i of scans[id].data.items) {
      if (!rows.has(i.key)) rows.set(i.key, { key: i.key, name: i.name, category: i.category, on: {} });
      rows.get(i.key).on[id] = i;
    }
    return CATEGORIES.map((c) => [c, [...rows.values()].filter((r) => {
      if (r.category !== c) return false;
      const have = ready.filter((id) => r.on[id]?.installed).length;
      return have > 0 && (!onlyDiff || have < ready.filter((id) => r.on[id]).length);
    })]).filter(([, r]) => r.length);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [scans, onlyDiff, machines.length]);

  const match = (id, other) => {
    const mine = Object.fromEntries(scans[id].data.items.map((i) => [i.key, i.installed]));
    pickMany(id, scans[other].data.items.filter((i) => i.installed && mine[i.key] === false).map((i) => i.key));
  };

  return (
    <>
      <header className="top">
        <div><h1>{t("compare")}</h1><p>{machines.length > 1 ? t("compareText") : t("compareOne")}</p></div>
        <label className="check"><input type="checkbox" checked={onlyDiff} onChange={(e) => setOnlyDiff(e.target.checked)} />{t("onlyDifferent")}</label>
        <button className="btn" disabled={busy} onClick={async () => { for (const id of machines) await scan(id); }}>{t("scanAll")}</button>
      </header>
      <div className="scroll">
        {waiting.length > 0 && (
          <ul className="pending">{waiting.map((id) => (
            <li key={id}><b>{nameOf(id)}</b><span>{scans[id]?.loading ? t("scanning") : scans[id]?.error || t("notScanned")}</span>
              {!scans[id]?.loading && <button className="btn" onClick={() => scan(id)}>{t("scanAgain")}</button>}</li>
          ))}</ul>
        )}
        {ready.length > 1 && (
          <table className="compare">
            <thead><tr><th /><>{ready.map((id) => (
              <th key={id} scope="col"><b>{nameOf(id)}</b><small>{scans[id].data.system}</small>
                <select value="" disabled={busy} aria-label={`${t("same")}: ${nameOf(id)}`} onChange={(e) => match(id, ready[+e.target.value])}>
                  <option value="" disabled>{t("same")}</option>
                  {ready.map((o, n) => o !== id && <option key={o} value={n}>{nameOf(o)}</option>)}
                </select></th>
            ))}</></tr></thead>
            {groups.map(([c, rows]) => (
              <tbody key={c}>
                <tr className="group"><th colSpan={ready.length + 1} scope="rowgroup">{t(c)}</th></tr>
                {rows.map((r) => (
                  <tr key={r.key}><th scope="row">{r.name}</th>
                    {ready.map((id) => {
                      const i = r.on[id];
                      if (!i) return <td key={id} />;
                      if (i.installed) return <td key={id} className="have"><Tick />{i.version || t("installedWord")}</td>;
                      const on = r.key in (picked[id] || {});
                      return <td key={id}><label className="check"><input type="checkbox" checked={on} disabled={busy} aria-label={`${r.name}, ${nameOf(id)}`} onChange={(e) => pick(id, r.key, e.target.checked)} /></label></td>;
                    })}</tr>
                ))}
              </tbody>
            ))}
          </table>
        )}
        {ready.length > 1 && !groups.length && <div className="message"><p>{t("noDifference")}</p></div>}
      </div>
    </>
  );
}
