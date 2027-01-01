const en = {
  thisComputer: "This computer", addMachine: "Add a machine", edit: "Edit", compare: "Compare machines",
  software: "Software", profiles: "Profiles",
  all: "All", language: "Languages", ide: "Editors", framework: "Frameworks", tool: "Tools", cloud: "Cloud",
  show: "Show", showAll: "Everything", showMissing: "Missing", showInstalled: "Installed",
  search: "Find a program", noMatch: "Nothing matches “{q}”.", noneHere: "Nothing to show with this filter.", clearFilter: "Show everything",
  ready: (a, b) => `${a} of ${b} programs are installed.`,
  scanning: "Looking at what is installed…", scanAgain: "Scan again", scanFailed: "The scan did not work", tryAgain: "Try again",
  installedWord: "installed", ofCount: (a, b) => `${a} of ${b}`,
  recommended: "Recommended", versionFor: "Version of {n}",
  install: (n) => `Install ${n}`, remove: (n) => `Remove ${n}`, toInstall: "To install", toRemove: "To remove", clear: "Clear",
  copyCommand: "Copy command", copied: "Copied",
  removeTitle: (n) => (n === 1 ? "Remove this program?" : `Remove these ${n} programs?`),
  removeNote: "Settings and project files stay where they are.", cancel: "Cancel",
  installing: (n, i, t) => `Installing ${n}, ${i} of ${t}`, removing: (n, i, t) => `Removing ${n}, ${i} of ${t}`, starting: "Starting…",
  on: "on {m}", stop: "Stop", stopping: "Stopping after this program…", showOutput: "Show output", hideOutput: "Hide output", close: "Close",
  doneInstall: (n) => `${n} installed`, doneRemove: (n) => `${n} removed`, doneSkip: (n) => `${n} already done`, doneFail: (n) => `${n} did not work`, doneStopped: "Stopped", connectionLost: "The connection was lost.",
  newTerminal: "Open a new terminal to use what was installed.", retry: "Try the failed ones again",
  sudoTitle: "Administrator password", sudoText: "System packages need it on {m}. CodeReady passes it to sudo and forgets it when you close the window.", sudoWrong: "That password was not accepted.",
  password: "Password", passphrase: "Key passphrase, if it has one", go: "Continue", skipSudo: "Continue without",
  sshTitle: "Sign in to {m}", sshText: "The password is kept until you close the window and is never saved.",
  machineNew: "Add a machine", machineEdit: "Edit machine", machineText: "A Linux computer or Mac that you can reach over SSH. Nothing has to be installed on it first.",
  name: "Name", nameHint: "Like “office server”", hostName: "Host name or IP address", userName: "User name", port: "Port", signIn: "Sign in with",
  authKey: "SSH key", authAgent: "SSH agent", authPassword: "Password", keyFile: "Key file", jump: "Jump host", jumpHint: "user@host, only if you go through another machine",
  strict: "Refuse machines that are not in known_hosts yet", save: "Save and connect", forget: "Forget this machine",
  profilesText: "A set of programs for a kind of work. Pick one and it selects what is missing.",
  profileReady: "Ready", profileMissing: (n) => `Select the ${n} missing`, missingOnly: "Missing",
  compareText: "The same list on every machine. Tick what should be added where.", compareOne: "Add another machine to compare this one with.",
  onlyDifferent: "Only differences", matchTo: "Make {a} match {b}", noDifference: "No differences. Both have the same programs.", scanAll: "Scan all", notScanned: "Not scanned", same: "Same as",
  theme: "Appearance", system: "System", light: "Light", dark: "Dark", lang: "Language",
  shortcut: "Create shortcut", shortcutBoth: "CodeReady is on your desktop and in the application menu.", shortcutMenu: "CodeReady is in the application menu.", shortcutDesktop: "CodeReady is on your desktop.",
  needsBash: "CodeReady needs a newer bash than the one macOS ships. Run this in Terminal, then scan again:",
  offline: "CodeReady's server is not running. Start codeready-web and reload this page.",
  noFlatpak: "Some editors come from Flathub. Install Flatpak to get them.", selectFlatpak: "Select Flatpak", noSudo: "sudo is missing on this machine, so system packages cannot be installed.",
  menu: "Settings",
};

const tr = {
  thisComputer: "Bu bilgisayar", addMachine: "Makine ekle", edit: "Düzenle", compare: "Makineleri karşılaştır",
  software: "Yazılımlar", profiles: "Profiller",
  all: "Tümü", language: "Diller", ide: "Editörler", framework: "Framework'ler", tool: "Araçlar", cloud: "Bulut",
  show: "Göster", showAll: "Hepsi", showMissing: "Eksikler", showInstalled: "Kurulular",
  search: "Program ara", noMatch: "“{q}” ile eşleşen bir şey yok.", noneHere: "Bu süzgeçle gösterilecek bir şey yok.", clearFilter: "Hepsini göster",
  ready: (a, b) => `${b} programdan ${a} tanesi kurulu.`,
  scanning: "Kurulu olanlara bakılıyor…", scanAgain: "Yeniden tara", scanFailed: "Tarama yapılamadı", tryAgain: "Yeniden dene",
  installedWord: "kurulu", ofCount: (a, b) => `${a} / ${b}`,
  recommended: "Önerilen", versionFor: "{n} sürümü",
  install: (n) => `${n} program kur`, remove: (n) => `${n} program kaldır`, toInstall: "Kurulacak", toRemove: "Kaldırılacak", clear: "Seçimi temizle",
  copyCommand: "Komutu kopyala", copied: "Kopyalandı",
  removeTitle: (n) => (n === 1 ? "Bu program kaldırılsın mı?" : `Bu ${n} program kaldırılsın mı?`),
  removeNote: "Ayarlar ve proje dosyaları yerinde kalır.", cancel: "Vazgeç",
  installing: (n, i, t) => `${n} kuruluyor, ${i} / ${t}`, removing: (n, i, t) => `${n} kaldırılıyor, ${i} / ${t}`, starting: "Başlıyor…",
  on: "{m} üzerinde", stop: "Durdur", stopping: "Bu programdan sonra duracak…", showOutput: "Çıktıyı göster", hideOutput: "Çıktıyı gizle", close: "Kapat",
  doneInstall: (n) => `${n} program kuruldu`, doneRemove: (n) => `${n} program kaldırıldı`, doneSkip: (n) => `${n} tanesi zaten tamamdı`, doneFail: (n) => `${n} tanesi olmadı`, doneStopped: "Durduruldu", connectionLost: "Bağlantı koptu.",
  newTerminal: "Kurulanları kullanmak için yeni bir terminal açın.", retry: "Olmayanları yeniden dene",
  sudoTitle: "Yönetici parolası", sudoText: "{m} üzerindeki sistem paketleri için gerekli. CodeReady parolayı sudo'ya iletir, pencere kapanınca unutur.", sudoWrong: "Parola kabul edilmedi.",
  password: "Parola", passphrase: "Anahtarın parolası, varsa", go: "Devam", skipSudo: "Parolasız devam et",
  sshTitle: "{m}: oturum aç", sshText: "Parola pencere kapanana kadar tutulur, hiçbir yere kaydedilmez.",
  machineNew: "Makine ekle", machineEdit: "Makineyi düzenle", machineText: "SSH ile ulaşabildiğiniz bir Linux bilgisayar ya da Mac. Üzerine önceden bir şey kurmanız gerekmez.",
  name: "Ad", nameHint: "“Ofis sunucusu” gibi", hostName: "Makine adı ya da IP adresi", userName: "Kullanıcı adı", port: "Port", signIn: "Oturum açma yolu",
  authKey: "SSH anahtarı", authAgent: "SSH agent", authPassword: "Parola", keyFile: "Anahtar dosyası", jump: "Ara makine (jump host)", jumpHint: "kullanıcı@makine, yalnız başka bir makine üzerinden geçiyorsanız",
  strict: "known_hosts içinde olmayan makineleri reddet", save: "Kaydet ve bağlan", forget: "Bu makineyi unut",
  profilesText: "Bir iş türü için hazır program takımı. Birini seçin, eksik olanlar işaretlensin.",
  profileReady: "Hazır", profileMissing: (n) => `Eksik ${n} programı seç`, missingOnly: "Eksik",
  compareText: "Her makinede aynı liste. Nereye ne eklenecekse işaretleyin.", compareOne: "Karşılaştırmak için bir makine daha ekleyin.",
  onlyDifferent: "Yalnız farklar", matchTo: "{a}, {b} gibi olsun", noDifference: "Fark yok. Aynı programlar kurulu.", scanAll: "Hepsini tara", notScanned: "Taranmadı", same: "Şunun gibi olsun",
  theme: "Görünüm", system: "Sistem", light: "Açık", dark: "Koyu", lang: "Dil",
  shortcut: "Kısayol oluştur", shortcutBoth: "CodeReady masaüstünüzde ve uygulama menüsünde.", shortcutMenu: "CodeReady uygulama menüsünde.", shortcutDesktop: "CodeReady masaüstünüzde.",
  needsBash: "CodeReady, macOS ile gelenden daha yeni bir bash istiyor. Terminal'de şunu çalıştırıp yeniden tarayın:",
  offline: "CodeReady sunucusu çalışmıyor. codeready-web'i başlatıp sayfayı yenileyin.",
  noFlatpak: "Bazı editörler Flathub'dan geliyor. Onlar için Flatpak kurun.", selectFlatpak: "Flatpak'ı seç", noSudo: "Bu makinede sudo yok, sistem paketleri kurulamaz.",
  menu: "Ayarlar",
};

export const languages = { en: "English", tr: "Türkçe" };
export const firstLanguage = () => ((navigator.language || "").toLowerCase().startsWith("tr") ? "tr" : "en");
export function translator(lang) {
  const table = lang === "tr" ? tr : en;
  return (key, ...args) => {
    const v = table[key] ?? en[key] ?? key;
    if (typeof v === "function") return v(...args);
    return args[0] && typeof args[0] === "object" ? v.replace(/\{(\w)\}/g, (_, k) => args[0][k] ?? "") : v;
  };
}
