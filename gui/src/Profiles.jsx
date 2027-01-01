import { Tick } from "./icons";

export default function Profiles({ t, lang, profiles, items, onPick, busy }) {
  const byKey = Object.fromEntries(items.map((i) => [i.key, i]));
  return (
    <div className="scroll">
      <p className="intro">{t("profilesText")}</p>
      <ul className="profiles">
        {profiles.map((p) => {
          const list = p.keys.map((k) => byKey[k]).filter(Boolean);     // some exist on Windows only
          const missing = list.filter((i) => !i.installed);
          return (
            <li key={p.id}>
              <div>
                <h2>{lang === "tr" ? p.name_tr : p.name}</h2>
                <p>{list.map((i, n) => <span key={i.key} className={i.installed ? "have" : ""}>{i.installed && <Tick />}{i.name}{n < list.length - 1 ? "," : ""}</span>)}</p>
              </div>
              <div className="meter" role="img" aria-label={t("ofCount", list.length - missing.length, list.length)}>{list.map((i) => <i key={i.key} className={i.installed ? "have" : ""} />)}</div>
              {missing.length ? <button className="btn" disabled={busy} onClick={() => onPick(missing.map((i) => i.key))}>{t("profileMissing", missing.length)}</button> : <span className="done"><Tick />{t("profileReady")}</span>}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
