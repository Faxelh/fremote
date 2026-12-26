"""Construit assets/ir/tv.json à partir de Flipper-IRDB (domaine public, CC0).

Usage : python3 tool/codes_ir.py <dossier Flipper-IRDB>
https://github.com/logickworkshop/Flipper-IRDB
"""
import collections, glob, json, os, re, sys

NOMS = {
    26: ["power", "power_toggle", "pwr", "on_off", "onoff", "power_on_off", "standby", "on/off",
         "power_tv", "tv_power", "power_on/off", "power_button", "pow", "on/stand-by", "escalade_tv_power", "power_seiki", "power_on"],
    24: ["vol_up", "volume_up", "vol+", "volume+", "volume_+", "vol_+", "volup"], 25: ["vol_dn", "vol_down", "volume_down", "vol-", "volume-", "volume_-", "vol_-", "voldown"],
    164: ["mute"], 166: ["ch_next", "ch_up", "channel_up", "ch+", "ch_+", "channel+", "prog+", "p+"], 167: ["ch_prev", "ch_dn", "ch_down", "channel_down", "ch-", "ch_-", "channel-", "prog-", "p-"],
    19: ["up"], 20: ["down"], 21: ["left"], 22: ["right"], 23: ["ok", "select", "enter"],
    4: ["back", "return"], 3: ["home", "smart_hub", "smart"], 82: ["menu"], 176: ["settings", "setup"],
    178: ["source", "input"], 165: ["info", "display"], 172: ["guide", "epg"], 175: ["subtitle", "cc", "subtitles"],
    85: ["play_pause", "playpause", "play"], 86: ["stop"], 87: ["next"], 88: ["prev", "previous"],
    89: ["rewind", "rew"], 90: ["fast_forward", "fast_fo", "ff", "forward"],
}
for d in range(10):
    NOMS[7 + d] = [str(d)]
TOUCHE = {n: k for k, ns in NOMS.items() for n in ns}
# Marques courantes en Afrique de l'Ouest ou récentes, dont les codes ne sont publiés
# nulle part : Fremote les propose et cherche le bon code parmi tous ceux qu'il connaît.
A_CHERCHER = ["ALiTOP", "ATL", "Bruhm", "Changhong", "CHiQ", "Coocaa", "East Point", "Hikers", "Homi", "Hyundai",
              "Icona London", "iLux", "Infinix", "Itel", "Konka", "Leadder", "LP", "Millennium", "Motorola", "Nasco",
              "Nokia", "OnePlus", "Polystar", "Realme", "Roch", "Sama", "Skyline", "Skyworth", "Smart Technology",
              "SPJ", "Starsat", "Syinix", "Tecno", "TYC", "Vestel", "Vitron", "Weyon"]
# Boîtiers et cartes TV rangés avec les téléviseurs dans la source.
PAS_DES_TV = {"APPLE", "WESTERN DIGITAL", "PINNACLE", "TERRATEC", "NETGEAR", "SWISSCOM", "VODAFONE", "O2", "ORANGE",
              "SOYO", "TELESYSTEM"}
PROTOS = {"NEC", "NECext", "NEC42", "NEC42ext", "Samsung32", "RC5", "RC5X", "RC6",
          "SIRC", "SIRC15", "SIRC20", "Kaseikyo", "RCA", "Pioneer"}
JOLI = {"DuraBrand DU-1301": "Durabrand", "ContinentalEdison": "Continental Edison", "DuraBrand": "Durabrand", "MontgomeryWard": "Montgomery Ward",
        "FINLUX": "Finlux", "Ffalcon": "FFalcon"}


def signaux(chemin):
    cour = {}
    with open(chemin, encoding="utf-8", errors="replace") as f:
        for ligne in f:
            cle, _, val = ligne.strip().partition(":")
            cle, val = cle.strip(), val.strip()
            if cle == "name":
                if cour:
                    yield cour
                cour = {}
            if cle:
                cour[cle] = val
    if cour:
        yield cour


def entier(octets):
    return int.from_bytes(bytes(int(o, 16) for o in octets.split()[:4]), "little")


def code(s):
    if s.get("type") == "parsed" and s.get("protocol") in PROTOS:
        return f'{s["protocol"]}:{entier(s["address"]):x}:{entier(s["command"]):x}'
    if s.get("type") == "raw":
        d = [int(x) for x in s.get("data", "").split()]
        # Une salve de moins de 1,5 s : au-delà, Android refuse d'émettre.
        while sum(d) > 1_500_000:
            d = d[:-2]
        if len(d) >= 8:
            return f'raw:{s.get("frequency", "38000")}:' + ",".join(map(str, d))
    return None


def fichiers(racine):
    """(marque, chemin) de chaque télécommande de télévision."""
    for dossier, _, noms in os.walk(os.path.join(racine, "TVs")):
        for nom in sorted(noms):
            if not nom.lower().endswith((".md", ".txt")):
                chemin = os.path.join(dossier, nom)
                yield os.path.relpath(chemin, os.path.join(racine, "TVs")).split(os.sep)[0], chemin
    plus = os.path.join(racine, "_Converted_", "IR_Plus")
    for chemin in sorted(glob.glob(os.path.join(plus, "*", "*", "*.ir"))):
        marque, nom = chemin.split(os.sep)[-2:]
        if re.search(r"(?i)(^|[^a-z])[a-z]?tv", nom) and not re.search(r"(?i)dvd|vcr|dtv|cable|sat|combo|center", nom) \
                and marque.upper() not in PAS_DES_TV:
            yield marque, chemin


def main(racine):
    marques, partage = collections.defaultdict(dict), collections.defaultdict(set)
    ecritures = {}
    for marque, chemin in fichiers(racine):
        marque = JOLI.get(marque, marque)
        # « SAMSUNG » et « Samsung » sont la même marque ; la première écriture vue gagne.
        jolie = marque if not marque.isupper() or len(marque) <= 3 else marque.title()
        marque = ecritures.setdefault(marque.lower(), jolie)
        touches = {}
        for s in signaux(chemin):
            nom = s.get("name", "").strip().lower().replace(" ", "_")
            t = TOUCHE.get(nom)
            c = code(s) if t else None
            # « Ok » passe avant « Enter » : le premier trouvé dans l'ordre des noms gagne.
            if c and (t not in touches or NOMS[t].index(nom) < touches[t][0]):
                touches[t] = (NOMS[t].index(nom), c)
        if 26 not in touches:
            continue
        marche = touches[26][1]
        g = marques[marque].setdefault(marche, [0, collections.defaultdict(collections.Counter)])
        g[0] += 1
        for t, (_, c) in touches.items():
            g[1][t][c] += 1
        if not marche.startswith("raw"):
            partage[marche].add(marque)
    sortie = {"marques": {}, "marche": sorted(partage, key=lambda c: (-len(partage[c]), c)), "chercher": []}
    for m in sorted(marques, key=str.lower):
        groupes = marques[m]
        lus = {k: v for k, v in groupes.items() if not k.startswith("raw")}
        # Un relevé brut ne sert que si la marque n'a rien de mieux.
        garde = lus or groupes
        sortie["marques"][m] = [
            {str(t): c.most_common(1)[0][0] for t, c in sorted(g[1].items())
             if lus == {} or not c.most_common(1)[0][0].startswith("raw")}
            for _, g in sorted(garde.items(), key=lambda kv: -kv[1][0])]
    connues = {m.lower() for m in sortie["marques"]}
    sortie["chercher"] = [m for m in A_CHERCHER if m.lower() not in connues]
    with open("assets/ir/tv.json", "w", encoding="utf-8") as f:
        json.dump(sortie, f, ensure_ascii=False, separators=(",", ":"))
    print(len(sortie["marques"]), "marques,", sum(map(len, sortie["marques"].values())), "télécommandes,",
          len(sortie["marche"]), "codes d'allumage,", len(sortie["chercher"]), "marques à chercher")
    return sortie


if __name__ == "__main__":
    main(sys.argv[1])
