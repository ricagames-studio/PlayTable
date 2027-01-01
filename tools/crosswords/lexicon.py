"""Build the offline PT lexicon from a local ptwiktionary Wiktextract .jsonl.gz.

Only used by editors. See rust/src/crosswords/CREDITS.md for provenance.
"""
import gzip
import json
import re
import sys
import unicodedata
from collections import Counter

from wordfreq import zipf_frequency


def fold(s):
    return unicodedata.normalize("NFD", s.upper()).encode("ascii", "ignore").decode()


BLOCK = {fold(w) for w in """
anal anus bunda bosta boceta buceta cacete caralho chupa chupar corno cu droga drogas
estupro estuprar foda foder fode fodi fodido fudido fuder gozar gozo maconha merda
mijo mijar porra peito penis pinto piroca porno prostituir puta puto putas saco
sexo sexual sexy tesao transar vagina veado viado xixi xoxota rola pau punheta
putaço aborto suicida suicidio matar nazista nazi racista rabo peido
assediar broxa bicha pica falo seio xota trepar cabrao nude nudes fdp
""".split()}
EXTRAS = set("""
app bio box chi cia del fox gra hit lia mec mix mor off pop set tag toa too van web
abra acha adao agra agro baby back bali beto bibi bike bora buda cabe cale call cave
chat chip clip coca cole cora core cult czar demo deva dica dita dora dual duma ecra esto
flat flex funk gaia gaza girl golo hard home host java joao kart king leia lide lili
live look luca lulu maia mane mara mari meca mete momo mona moto must nego nele nick nico
nino olga ouca over para paul pero play plus pole punk push rita rush same save sena shot
show sida soft spam spin surf tejo tico tina tupi yang zika zulu
""".upper().split())
BAD = re.compile(
    r"\b(p[eê]nis|genitais|genital|vagina|vulva|testículo|sexual\w*|sexos?|"
    r"prostitu\w*|ânus|porn\w*|vulgar|chulo|pejorativ\w*|ofensiv\w*|esperma|"
    r"obsceno|racista|estupro|suicídio|nazis\w*|homossexual|merda|droga|"
    r"palavrão|caralho|buceta|defecar|fezes|masturb\w*|erótic\w*)\b", re.I)
META = re.compile(
    r"^(?:forma |sigla |abreviatura |variante |grafia |ortografia |"
    r"plural de |feminino de |(?:o )?mesmo que |ver |vide |nome própri|"
    r"primeira pessoa|segunda pessoa|terceira pessoa|[0-9]|diminutivo de )", re.I)
POS = ["noun", "verb", "adj", "adv", "num", "pron", "prep", "conj", "intj"]
EXCLUDE = {"vulgar", "offensive", "derogatory", "obsolete", "archaic", "abbreviation",
           "Portugal", "rare", "slang", "uncommon", "initialism", "nonstandard",
           "historical", "dated", "pejorative", "misspelling", "alternative"}

# Short, unambiguous descriptions for the introductory grids and common homographs.
EDITORIAL = {
    "amor": "Sentimento de carinho e afeto profundo.",
    "mar": "Grande extensão de água salgada.",
    "ramo": "Parte que se desprende do tronco de uma árvore e produz folhas.",
    "aro": "Peça circular, como a que sustenta o pneu de uma bicicleta.",
    "mora": "Atraso no cumprimento de uma obrigação.",
    "sol": "Estrela que ilumina e aquece a Terra.",
    "gato": "Felino doméstico que costuma ronronar.",
    "bola": "Objeto redondo usado em esportes e brincadeiras.",
    "lua": "Satélite natural da Terra.",
    "rio": "Curso natural de água que corre em direção ao mar, a um lago ou a outro rio.",
    "rato": "Pequeno roedor de cauda comprida.",
    "rota": "Caminho escolhido para chegar a um destino.",
    "arte": "Criação de obras que expressam ideias e sentimentos.",
    "casa": "Construção usada como moradia.",
    "café": "Bebida feita com os grãos torrados e moídos do cafeeiro.",
    "rosa": "Flor da roseira, muitas vezes perfumada.",
    "ação": "Ato de fazer alguma coisa.",
    "pão": "Alimento assado feito de massa de farinha e água.",
    "avó": "Mãe do pai ou da mãe de uma pessoa.",
    "luz": "O que permite aos olhos enxergar os objetos.",
    "azul": "Cor do céu em um dia sem nuvens.",
    "terra": "Solo em que as plantas criam raízes.",
    "água": "Líquido sem cor e sem cheiro essencial à vida.",
    "lar": "Lugar onde se vive e se sente em casa.",
    "arco": "Estrutura curva que pode sustentar uma ponte ou um portal.",
    "caro": "Que custa muito dinheiro.",
    "roca": "Instrumento usado para fiar lã ou outras fibras.",
    "cor": "Qualidade visual que distingue, por exemplo, o vermelho do azul.",
    "era": "Período da história marcado por acontecimentos importantes.",
    "rei": "Monarca que governa um reino.",
    "lei": "Regra que estabelece direitos ou deveres.",
    "asa": "Parte do corpo que permite o voo de aves e insetos.",
    "dia": "Intervalo de tempo de 24 horas.",
    "ora": "Neste momento, agora.",
    "amo": "Pessoa que tem criados a seu serviço.",
    "boa": "Que tem qualidade ou bondade.",
    "bom": "Que tem qualidades positivas.",
    "com": "Preposição que indica companhia, entre outros sentidos.",
    "dom": "Talento natural para alguma atividade.",
    "dor": "Sensação de desconforto físico ou emocional.",
    "ele": "Pronome que indica uma pessoa ou coisa de quem se fala.",
    "fez": "Forma do verbo fazer que indica uma ação passada.",
    "mal": "De maneira ruim ou incorreta.",
    "mil": "Dez centenas.",
    "olá": "Cumprimento usado ao encontrar alguém.",
    "ovo": "Estrutura com casca que as aves põem para se reproduzir.",
    "pôr": "Colocar algo em algum lugar.",
    "seu": "Que pertence à pessoa de quem se fala ou a quem se dirige a palavra.",
    "soa": "Produz som, como um sino ao tocar.",
    "som": "Vibração que pode ser percebida pelo ouvido.",
    "sua": "Forma feminina do pronome possessivo seu.",
    "ter": "Possuir ou contar com algo.",
    "tia": "Irmã da mãe ou do pai.",
    "tom": "Altura de um som ou variação de uma cor.",
    "tua": "Que pertence a ti.",
    "uau": "Expressão de surpresa ou admiração.",
    "vai": "Forma do verbo ir que indica deslocamento.",
    "ver": "Perceber por meio dos olhos.",
    "vôlei": "Esporte em que duas equipes tentam fazer a bola tocar o chão do outro lado da rede.",
}


def extract(source):
    entries, forms = {}, {}
    for raw in gzip.open(source):
        row = json.loads(raw)
        word = row.get("word", "")
        pos = row.get("pos")
        if (row.get("lang_code") != "pt" or pos not in POS
                or not re.fullmatch("[a-záàâãéêíóôõúç]{3,9}", word) or fold(word) in BLOCK):
            continue
        tags = set(row.get("tags", []))
        for n, sense in enumerate(row.get("senses", [])):
            flags = tags.union(sense.get("tags", []))
            if flags & EXCLUDE:
                continue
            if "form-of" in flags:
                if pos == "verb" and sense.get("form_of"):
                    forms[word] = sense["form_of"][0]["word"]
                continue
            text = " ".join(sense.get("glosses", [""])[-1].split()).strip(" ;.:")
            if (not 5 <= len(text) <= 150 or META.match(text) or BAD.search(text)
                    or re.search(r"[\[\]{}<>|=…₀-₉]|https?:|\d{3}|\b[A-Z]{3,}\b", text)
                    or not text[0].isalpha() or fold(text) == fold(word)
                    or text.count("(") != text.count(")")):
                continue
            rank = (POS.index(pos), n, "figuratively" in flags)
            if word not in entries or rank < entries[word][0]:
                entries[word] = rank, text[0].upper() + text[1:] + "."
            break
    for word, text in EDITORIAL.items():
        entries[word] = (-1, 0, False), text
    for word, base in forms.items():
        if word not in entries and base in entries and entries[base][0][0] == 1:
            entries[word] = (10, 0, False), f"De {base}. {entries[base][1]}"
    best = {}
    for word, (rank, text) in entries.items():
        key = fold(word)
        freq = zipf_frequency(word, "pt")
        if rank[0] >= 10 and freq < 3.4 or freq < 2.75 and rank[0] >= 0:
            continue
        # Keep one readable entry per accentless spelling. Inflections are bonuses.
        tier = 3
        if rank[0] < 0:
            tier = 0
        elif rank[0] < 4 and rank[1] < 3 and key not in EXTRAS:
            tier = 0 if freq >= 4.35 else 1 if freq >= 3.75 else 2 if freq >= 3.25 else 3
            if len(key) == 3 and freq < 3.8:
                tier = 3
        item = (tier, rank[0] >= 10, rank[0] >= 0, -freq, word, text)
        if key not in best or item < best[key]:
            best[key] = item
    return best


if __name__ == "__main__":
    words = extract(sys.argv[1])
    print("# PT · Wikcionário / Wiktextract · seleção e adaptações PlayTable · CC BY-SA 4.0")
    print("# https://pt.wiktionary.org/ · https://creativecommons.org/licenses/by-sa/4.0/ · CREDITS.md")
    for key, (tier, _, _, _, word, text) in sorted(words.items()):
        print(tier, key, word.upper(), text, sep="\t")
    print(Counter(row[0] for row in words.values()), file=sys.stderr)
