// Čistič pro Mac
// Grafická aplikace nad skriptem cistic.sh, který je přibalený v aplikaci.
// Skript dělá všechnu práci (hledání i mazání), aplikace jen zobrazuje
// položky, nechá tě je vybrat a ukáže průběh úklidu.

import SwiftUI
import AppKit
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: Jazyk

/// Aplikace mluví česky, když je čeština první jazyk systému, jinak anglicky.
let cesky: Bool = (Locale.preferredLanguages.first ?? "en").hasPrefix("cs")

/// Text v jazyce aplikace: L("česky", "english")
func L(_ cs: String, _ en: String) -> String { cesky ? cs : en }

// MARK: Podpora

let KOFI = "https://ko-fi.com/martinfilip"
let REPO = "https://github.com/Berwiin/macos_cleaner"
let kavova = Color(red: 1.0, green: 0.70, blue: 0.12)

func otevri(_ adresa: String) {
    if let url = URL(string: adresa) { NSWorkspace.shared.open(url) }
}

/// QR kód jako obrázek (ostré čtverečky, bez rozmazání).
func qrObrazek(_ text: String) -> NSImage? {
    let filtr = CIFilter.qrCodeGenerator()
    filtr.message = Data(text.utf8)
    filtr.correctionLevel = "M"
    guard let vystup = filtr.outputImage else { return nil }
    let zvetseny = vystup.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
    let rep = NSCIImageRep(ciImage: zvetseny)
    let obraz = NSImage(size: rep.size)
    obraz.addRepresentation(rep)
    return obraz
}

// MARK: Data

struct Polozka: Identifiable, Hashable {
    let id: String
    let hloubkova: Bool
    let kb: Int            // -1 znamená, že velikost neznáme
    let nazev: String
    let poznamka: String
    let zablokovana: Bool
}

func lidsky(_ kb: Int) -> String {
    if kb < 0 { return "" }
    if kb >= 1_048_576 {
        let t = (kb * 10 + 524_288) / 1_048_576
        return "\(t / 10)\(cesky ? "," : ".")\(t % 10) GB"
    }
    if kb >= 1024 { return "\((kb + 512) / 1024) MB" }
    return "\(kb) KB"
}

func pocetPolozek(_ n: Int) -> String {
    if !cesky { return n == 1 ? "1 item" : "\(n) items" }
    switch n {
    case 1: return "1 položka"
    case 2...4: return "\(n) položky"
    default: return "\(n) položek"
    }
}

/// Volné místo na disku v KB.
func volneMisto() -> Int {
    let url = URL(fileURLWithPath: NSHomeDirectory())
    if let hodnoty = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
       let volno = hodnoty.volumeAvailableCapacity {
        return volno / 1024
    }
    return 0
}

// MARK: Spouštění skriptu

enum Skript {
    static var cesta: String {
        Bundle.main.path(forResource: "cistic", ofType: "sh") ?? ""
    }

    static func prostredi() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["CISTIC_APP"] = "1"
        env["CISTIC_LANG"] = cesky ? "cs" : "en"
        if env["LANG"] == nil { env["LANG"] = "en_US.UTF-8" }
        return env
    }

    /// Spustí skript a vrátí celý jeho výstup.
    static func spust(_ argumenty: [String]) async -> String {
        let skript = cesta
        let env = prostredi()
        return await withCheckedContinuation { (pokracuj: CheckedContinuation<String, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let proces = Process()
                proces.executableURL = URL(fileURLWithPath: "/bin/zsh")
                proces.arguments = [skript] + argumenty
                proces.environment = env
                let roura = Pipe()
                proces.standardOutput = roura
                proces.standardError = FileHandle.nullDevice
                proces.standardInput = FileHandle.nullDevice
                do {
                    try proces.run()
                } catch {
                    pokracuj.resume(returning: "")
                    return
                }
                let data = roura.fileHandleForReading.readDataToEndOfFile()
                proces.waitUntilExit()
                pokracuj.resume(returning: String(decoding: data, as: UTF8.self))
            }
        }
    }

    /// Spustí skript a každý řádek výstupu hned předá dál (pro průběh úklidu).
    static func spustPrubezne(_ argumenty: [String], radek: @escaping @MainActor (String) -> Void) async {
        let proces = Process()
        proces.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proces.arguments = [cesta] + argumenty
        proces.environment = prostredi()
        let roura = Pipe()
        proces.standardOutput = roura
        proces.standardError = FileHandle.nullDevice
        proces.standardInput = FileHandle.nullDevice
        do {
            try proces.run()
        } catch {
            await radek(L("Skript se nepodařilo spustit: ", "Couldn't start the script: ") + error.localizedDescription)
            return
        }
        do {
            for try await r in roura.fileHandleForReading.bytes.lines {
                await radek(r)
            }
        } catch {
            await radek(L("Čtení výstupu se přerušilo.", "Reading the output was interrupted."))
        }
    }
}

// MARK: Model

@MainActor
final class Model: ObservableObject {
    enum Stav { case hledam, cistim, hotovo }

    @Published var polozky: [Polozka] = []
    @Published var vybrane: Set<String> = []
    @Published var stav: Stav = .hledam
    @Published var log: [String] = []
    @Published var volne: Int = volneMisto()
    @Published var uvolneno: Int? = nil
    @Published var chybiPristup = false
    @Published var zobrazAnalyzu = false
    @Published var zobrazPodporu = false
    @Published var analyzuji = false
    @Published var analyza = ""

    var zaneprazdneno: Bool { stav != .hotovo || analyzuji }
    var bezpecne: [Polozka] { polozky.filter { !$0.hloubkova } }
    var hloubkove: [Polozka] { polozky.filter { $0.hloubkova } }

    var vybraneKB: Int {
        polozky
            .filter { vybrane.contains($0.id) && $0.kb > 0 }
            .reduce(0) { soucet, p in soucet + p.kb }
    }

    var souhrnVyberu: String {
        if vybrane.isEmpty { return L("Nic není vybráno", "Nothing selected") }
        return L("Vybráno: \(pocetPolozek(vybrane.count)), zhruba \(lidsky(vybraneKB))",
                 "Selected: \(pocetPolozek(vybrane.count)), about \(lidsky(vybraneKB))")
    }

    var zpravaPotvrzeni: String {
        let vyb = polozky.filter { vybrane.contains($0.id) }
        var radky: [String] = []
        for p in vyb {
            if p.kb > 0 {
                radky.append("• \(p.nazev) (\(lidsky(p.kb)))")
            } else {
                radky.append("• \(p.nazev)")
            }
        }
        var text = radky.joined(separator: "\n")
        if vyb.contains(where: { $0.id == "kos" }) {
            text += "\n\n" + L("Koš se vysype natrvalo.", "The Trash will be emptied permanently.")
        }
        if vyb.contains(where: { $0.hloubkova }) {
            text += "\n\n" + L("Hloubkové položky se budou muset znovu stáhnout.", "Deep cleanup items will have to be downloaded again.")
        }
        if vyb.contains(where: { $0.id == "tm" }) {
            text += "\n" + L("macOS se zeptá na heslo správce.", "macOS will ask for an administrator password.")
        }
        return text
    }

    func prohledat() async {
        stav = .hledam
        let vystup = await Skript.spust(["polozky"])
        var nove: [Polozka] = []
        var bezPristupu = false
        for radek in vystup.split(separator: "\n") {
            guard radek.hasPrefix("@@") else { continue }
            let pole = radek.dropFirst(2)
                .split(separator: "\t", omittingEmptySubsequences: false)
                .map { String($0) }
            if pole.first == "fda" {
                bezPristupu = true
                continue
            }
            guard pole.count >= 6 else { continue }
            nove.append(Polozka(
                id: pole[0],
                hloubkova: pole[1] == "hloubkove",
                kb: Int(pole[2]) ?? -1,
                nazev: pole[3],
                poznamka: pole[4].replacingOccurrences(of: "\u{1F}", with: "\n"),
                zablokovana: pole[5] == "1"
            ))
        }
        polozky = nove
        chybiPristup = bezPristupu
        vybratBezpecne()
        volne = volneMisto()
        stav = .hotovo
    }

    func vybratBezpecne() {
        vybrane = Set(bezpecne.filter { !$0.zablokovana && $0.id != "kos" }.map { $0.id })
    }

    func prepni(_ p: Polozka, _ zapnuto: Bool) {
        if zapnuto { vybrane.insert(p.id) } else { vybrane.remove(p.id) }
    }

    func vycistit() async {
        let idcka = polozky.filter { vybrane.contains($0.id) }.map { $0.id }
        guard !idcka.isEmpty else { return }
        let pred = volneMisto()
        log = []
        uvolneno = nil
        stav = .cistim
        await Skript.spustPrubezne(["smaz"] + idcka) { r in
            self.log.append(r)
        }
        let po = volneMisto()
        uvolneno = max(0, po - pred)
        await prohledat()
    }

    func analyzovat() async {
        analyza = ""
        analyzuji = true
        zobrazAnalyzu = true
        let vystup = await Skript.spust(["analyza"])
        analyza = vystup.trimmingCharacters(in: .whitespacesAndNewlines)
        analyzuji = false
    }

    func otevritNastaveniPristupu() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }
}

// MARK: Aplikace

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct CisticApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = Model()

    var body: some Scene {
        WindowGroup(L("Čistič", "Cleaner")) {
            HlavniOkno()
                .environmentObject(model)
                .frame(minWidth: 640, minHeight: 560)
        }
        .windowResizability(.contentMinSize)
    }
}

// MARK: Okna

struct HlavniOkno: View {
    @EnvironmentObject var model: Model
    @State private var potvrdit = false

    var body: some View {
        VStack(spacing: 0) {
            hlavicka
            Divider()
            obsah
            Divider()
            paticka
        }
        .task { await model.prohledat() }
        .sheet(isPresented: $model.zobrazPodporu) {
            PodporaOkno()
        }
        .sheet(isPresented: $model.zobrazAnalyzu) {
            AnalyzaOkno().environmentObject(model)
        }
        .alert(L("Vyčistit vybrané položky?", "Clean the selected items?"), isPresented: $potvrdit) {
            Button(L("Vyčistit", "Clean"), role: .destructive) {
                Task { await model.vycistit() }
            }
            Button(L("Zrušit", "Cancel"), role: .cancel) {}
        } message: {
            Text(model.zpravaPotvrzeni)
        }
    }

    var hlavicka: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "sparkles")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Čistič", "Cleaner")).font(.title2.bold())
                Text(L("Volné místo: ", "Free space: ") + lidsky(model.volne)).foregroundStyle(.secondary)
            }
            Spacer()
            if let u = model.uvolneno, u > 0 {
                Text(L("Uvolněno ", "Freed ") + lidsky(u))
                    .fontWeight(.semibold)
                    .foregroundStyle(.green)
            }
            Button {
                model.zobrazPodporu = true
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "cup.and.saucer.fill")
                        .foregroundStyle(kavova)
                    Text(L("Podpořit", "Support"))
                }
            }
            .help(L("Čistič je zdarma. Jestli ti pomohl, kafe na Ko-fi potěší.",
                    "Cleaner is free. If it helped you, a coffee on Ko-fi is welcome."))
            Button {
                Task { await model.analyzovat() }
            } label: {
                Label(L("Analýza disku", "Disk analysis"), systemImage: "chart.pie")
            }
            .disabled(model.zaneprazdneno)
            Button {
                Task { await model.prohledat() }
            } label: {
                Label(L("Prohledat", "Scan"), systemImage: "arrow.clockwise")
            }
            .disabled(model.zaneprazdneno)
        }
        .padding(16)
    }

    @ViewBuilder var obsah: some View {
        switch model.stav {
        case .hledam:
            VStack(spacing: 12) {
                ProgressView()
                Text(L("Hledám, co jde uklidit…", "Looking for things to clean…")).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .cistim:
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(L("Uklízím…", "Cleaning…")).fontWeight(.semibold)
                }
                ScrollView {
                    Text(model.log.joined(separator: "\n"))
                        .font(.system(.callout, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .defaultScrollAnchor(.bottom)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        case .hotovo:
            seznam
        }
    }

    var seznam: some View {
        List {
            if model.chybiPristup {
                Section {
                    HStack(spacing: 10) {
                        Image(systemName: "lock.shield").foregroundStyle(.orange)
                        Text(L("Čistič nemá plný přístup k disku, takže koš a pár dalších míst nevidí.",
                               "Cleaner doesn't have Full Disk Access, so it can't see the Trash and a few other places."))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(L("Otevřít nastavení", "Open Settings")) { model.otevritNastaveniPristupu() }
                    }
                    .padding(.vertical, 4)
                }
            }
            if model.polozky.isEmpty {
                Text(L("Není co uklízet.", "Nothing to clean."))
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 8)
            }
            if !model.bezpecne.isEmpty {
                Section {
                    ForEach(model.bezpecne) { p in
                        RadekPolozky(polozka: p)
                    }
                } header: {
                    Text(L("Bezpečný úklid · všechno se samo vytvoří znovu", "Safe cleanup · everything is recreated automatically"))
                }
            }
            if !model.hloubkove.isEmpty {
                Section {
                    ForEach(model.hloubkove) { p in
                        RadekPolozky(polozka: p)
                    }
                } header: {
                    Text(L("Hloubkový úklid · tyhle věci se budou muset znovu stáhnout", "Deep cleanup · these will have to be downloaded again"))
                }
            }
        }
        .listStyle(.inset)
    }

    var paticka: some View {
        HStack(spacing: 12) {
            Text(model.souhrnVyberu).foregroundStyle(.secondary)
            Spacer()
            Button(L("Vybrat bezpečné", "Select safe items")) { model.vybratBezpecne() }
                .disabled(model.zaneprazdneno)
            Button {
                potvrdit = true
            } label: {
                Text(L("Vyčistit vybrané", "Clean selected")).frame(minWidth: 120)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.defaultAction)
            .disabled(model.vybrane.isEmpty || model.zaneprazdneno)
        }
        .padding(16)
    }
}

struct RadekPolozky: View {
    @EnvironmentObject var model: Model
    let polozka: Polozka

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Toggle("", isOn: Binding(
                get: { model.vybrane.contains(polozka.id) },
                set: { zapnuto in model.prepni(polozka, zapnuto) }
            ))
            .toggleStyle(.checkbox)
            .labelsHidden()
            .disabled(polozka.zablokovana || model.zaneprazdneno)

            VStack(alignment: .leading, spacing: 3) {
                Text(polozka.nazev).fontWeight(.medium)
                if !polozka.poznamka.isEmpty {
                    Text(polozka.poznamka)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            Text(lidsky(polozka.kb))
                .monospacedDigit()
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .opacity(polozka.zablokovana ? 0.5 : 1)
    }
}

struct PodporaOkno: View {
    @Environment(\.dismiss) private var zavrit

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "cup.and.saucer.fill")
                .font(.system(size: 34))
                .foregroundStyle(kavova)
            Text(L("Tenhle projekt běží na kávě", "This project runs on coffee"))
                .font(.title2.bold())
            Text(L("Čistič je zdarma pro všechny. Jestli ti uvolnil místo na Macu, kup mi jednu.",
                   "Cleaner is free for everyone. If it freed up space on your Mac, buy me one."))
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if let qr = qrObrazek(KOFI) {
                Image(nsImage: qr)
                    .interpolation(.none)
                    .resizable()
                    .frame(width: 170, height: 170)
                    .padding(12)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .onTapGesture { otevri(KOFI) }
                    .help(KOFI)
            }
            Text(L("Naskenuj telefonem, nebo klikni:", "Scan it with your phone, or click:"))
                .font(.caption)
                .foregroundStyle(.secondary)

            Button {
                otevri(KOFI)
            } label: {
                Label(L("Podpořit na Ko-fi", "Support on Ko-fi"), systemImage: "cup.and.saucer.fill")
                    .foregroundStyle(Color.black)
                    .frame(minWidth: 220)
            }
            .buttonStyle(.borderedProminent)
            .tint(kavova)
            .controlSize(.large)
            Link("ko-fi.com/martinfilip", destination: URL(string: KOFI)!)
                .font(.callout)

            Divider().padding(.vertical, 4)

            Button {
                otevri(REPO)
            } label: {
                Label(L("Hvězdička na GitHubu taky pomůže", "A star on GitHub helps too"), systemImage: "star.fill")
            }
            .buttonStyle(.link)

            Button(L("Zavřít", "Close")) { zavrit() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(28)
        .frame(width: 420)
    }
}

struct AnalyzaOkno: View {
    @EnvironmentObject var model: Model
    @Environment(\.dismiss) private var zavrit

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L("Analýza disku", "Disk analysis")).font(.title3.bold())
                Spacer()
                Button(L("Zavřít", "Close")) { zavrit() }
                    .keyboardShortcut(.cancelAction)
            }
            if model.analyzuji {
                VStack(spacing: 12) {
                    ProgressView()
                    Text(L("Počítám, u plného disku to může trvat i pár minut…", "Measuring, on a full disk this can take a few minutes…"))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    Text(model.analyza)
                        .font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 660, minHeight: 540)
    }
}
