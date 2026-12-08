#!/bin/bash
# Entrypoint de codelab-dev. Sept roles :
#
#   1. Cles hote SSH persistantes. Elles sont regenerees par apt au moment du
#      build : sans les persister, elles changent a chaque recreation du
#      conteneur (reinstall, mise a jour d'image), ce qui fait echouer VS Code
#      Remote-SSH (MitmPortForwardingDisabled). Generees une seule fois dans
#      CODELAB_SSH_DIR/host_keys, recopiees vers /etc/ssh a chaque demarrage.
#
#   2. Cles autorisees, une par machine. CODELAB_SSH_DIR/authorized_keys.d/
#      contient un fichier "<nom>.pub" par ordinateur ; authorized_keys est
#      reconstruit a partir de ce dossier au demarrage. Autoriser une
#      machine = y deposer un fichier puis redemarrer le conteneur ; lui
#      retirer l'acces = supprimer ce fichier. C'est la SEULE source : il n'y
#      a pas de variable d'environnement qui injecte une cle au passage, donc
#      pas de cle autorisee dont l'origine ne se lise pas dans ce dossier.
#
#   3. Identifiants Postgres dans les shells SSH. Un sshd ne fait pas heriter
#      ses sessions de l'environnement du process qui l'a lance (comportement
#      OpenSSH normal), donc on les ecrit dans /etc/profile.d (shells de
#      login) et on source ce fichier depuis ~/.bashrc (shells interactifs
#      non-login, dont Remote-SSH de VS Code).
#
#   4. Environnement Codex (compte ChatGPT). CODEX_HOME pointe sur
#      /workspace/.codex, cree ici (Codex ne cree pas ce dossier et refuse
#      de demarrer s'il manque) :
#      l'authentification et le config.toml survivent ainsi a une recreation
#      du conteneur, alors qu'ils seraient perdus sous /home/vscode.
#
#   4 bis. Environnement Claude Code. CLAUDE_CONFIG_DIR pointe sur
#      /workspace/.claude-code, pour la meme raison que Codex : la connexion
#      survit a une mise a jour de l'image.
#
#   5. Permissions du workspace. /workspace est partage avec Dagster et
#      app-manager, qui y ecrivent en root. Le socle (groupe commun, setgid,
#      umask 002) est pose plus bas.
#
#   6. Ne jamais bloquer le demarrage. Ce service n'a volontairement pas de
#      "depends_on: service_healthy" (certains orchestrateurs laissent le
#      conteneur en "Created" si Postgres tarde a l'installation), donc
#      credentials.env peut ne pas
#      encore exister au premier boot : on l'attend brievement, puis on
#      demarre quand meme. SSH reste utilisable sans la base.
set -e

# Herite par sshd et par tout ce que cet entrypoint lance. Sans cet umask,
# le bit setgid pose sur /workspace donne le bon GROUPE aux fichiers crees,
# mais en lecture seule pour ce groupe (0644) -- les autres services ne
# pourraient toujours pas les modifier.
umask 002

SSH_USER="${CODELAB_SSH_USER:-vscode}"
SSH_DIR="${CODELAB_SSH_DIR:-/var/lib/codelab/ssh}"
HOST_KEYS_DIR="$SSH_DIR/host_keys"
AUTHORIZED_KEYS="$SSH_DIR/authorized_keys"
KEYS_D="$SSH_DIR/authorized_keys.d"
# Empreinte de la derniere reconstruction, utilisee pour distinguer deux
# lignes d'authorized_keys qui se ressemblent : une cle ajoutee a la main
# apres coup (a recuperer) et une cle que NOUS avons ecrite au demarrage
# precedent puis retiree du dossier depuis (a laisser mourir). Sans elle,
# supprimer un .pub ne retirerait rien -- la cle serait reprise pour une
# ajoutee a la main au demarrage suivant.
DERIVED_SNAPSHOT="$SSH_DIR/.derived-keys"
ENV_FILE="${CODELAB_ENV_FILE:-/var/lib/codelab/config/credentials.env}"
PROFILE=/etc/profile.d/codelab-pg.sh
# Le crochet qui donne a chaque shell le compte Postgres du projet ou il se
# trouve (voir le gardien des bases, plus bas).
BASES_DU_DOSSIER=/usr/local/share/codelab/bases-du-dossier.sh
UMASK_PROFILE=/etc/profile.d/codelab-umask.sh
CODEX_PROFILE=/etc/profile.d/codelab-codex.sh
CLAUDE_PROFILE=/etc/profile.d/codelab-claude.sh
# Le .gitconfig vit dans /workspace (voir la section git plus bas) ;
# ~/.gitconfig n'est qu'un lien vers lui.
GITCONFIG_LIEN=/home/vscode/.gitconfig
BASHRC=/home/vscode/.bashrc

# --------------------- permissions partagees sur /workspace ---------------------
#
# /workspace est ecrit par trois services aux identites differentes : les
# sessions SSH en "vscode" (uid 1000), Dagster et app-manager en root. Sans
# precaution, un fichier produit par un job Dagster sort en "root:root 0644"
# et n'est plus modifiable depuis VS Code -- et l'inverse est vrai aussi.
#
# Trois mecanismes, tous les trois necessaires :
#   1. le groupe "codelab" (gid 2000), present dans les trois images sous le
#      MEME numero -- le noyau ne connait que des numeros ;
#   2. le bit setgid (2775) : un fichier cree herite du groupe du dossier
#      parent, pas du groupe primaire de son createur ;
#   3. umask 002 (pose plus haut) : sans lui le setgid donne le bon groupe,
#      mais en lecture seule.
#
# La passe recursive sur les fichiers deja presents ne tourne qu'une fois,
# tracee par un marqueur. Supprimer /workspace/.codelab/permissions-v2 force
# une reapplication complete au prochain demarrage : c'est la reparation a
# tenter en premier si un fichier resiste.
CODELAB_GROUP="${CODELAB_GROUP:-codelab}"
WORKSPACE_DIR="${WORKSPACE:-/workspace}"
PERM_MARKER="$WORKSPACE_DIR/.codelab/permissions-v2"

mkdir -p "$WORKSPACE_DIR"
chgrp "$CODELAB_GROUP" "$WORKSPACE_DIR" 2>/dev/null || true
chmod 2775 "$WORKSPACE_DIR" 2>/dev/null || true
# ACL par defaut : filet supplementaire pour les processus qui reimposent
# leur propre umask. Optionnel -- sans support ACL, les trois mecanismes
# ci-dessus suffisent.
setfacl -d -m "g:$CODELAB_GROUP:rwx" "$WORKSPACE_DIR" 2>/dev/null || true

if [ ! -f "$PERM_MARKER" ]; then
    echo "[codelab-dev] premiere passe de permissions sur $WORKSPACE_DIR..."
    # Le groupe d'abord, les droits ensuite : un chmod g+w sur un fichier
    # encore dans le mauvais groupe ne servirait a rien. Le X majuscule ne
    # rend executables que les dossiers, pas chaque fichier de code.
    chgrp -R "$CODELAB_GROUP" "$WORKSPACE_DIR" 2>/dev/null || true
    chmod -R g+rwX "$WORKSPACE_DIR" 2>/dev/null || true
    find "$WORKSPACE_DIR" -type d -exec chmod g+s {} + 2>/dev/null || true
    setfacl -R -d -m "g:$CODELAB_GROUP:rwx" "$WORKSPACE_DIR" 2>/dev/null || true
    mkdir -p "$(dirname "$PERM_MARKER")"
    echo "Supprimer ce fichier force une reapplication complete au prochain demarrage." > "$PERM_MARKER"
    chgrp "$CODELAB_GROUP" "$(dirname "$PERM_MARKER")" "$PERM_MARKER" 2>/dev/null || true
    chmod 2775 "$(dirname "$PERM_MARKER")" 2>/dev/null || true
fi

# ET UNE PASSE DE RATTRAPAGE A CHAQUE DEMARRAGE.
#
# Le marqueur ci-dessus ne protege qu'UNE passe complete, et c'est voulu :
# un chgrp -R sur un gros workspace coute plusieurs secondes a chaque
# demarrage. Mais il laissait un trou. /workspace est partage avec les
# autres conteneurs -- Dagster y amorce des dossiers, et un projet clone
# depuis une autre session nait avec le groupe et les droits de qui l'a
# cree. Ces entrees-la arrivent APRES la premiere passe, donc plus rien ne
# les rattrapait : vscode les voyait sans pouvoir y ecrire, et « git config »
# ou un simple enregistrement echouait sur un refus de droits.
#
# Celle-ci ne touche QUE ce qui ne va pas : find ecarte d'emblee les entrees
# deja conformes, donc le cas courant ne coute qu'un parcours. Rien a
# corriger, rien d'ecrit.
echo "[codelab-dev] rattrapage des permissions du workspace..."
find "$WORKSPACE_DIR" \! -group "$CODELAB_GROUP" -exec chgrp "$CODELAB_GROUP" {} + 2>/dev/null || true
# -perm -g+w ne garde que ce qui A deja le droit : la negation garde donc ce
# qui ne l'a pas. Le X majuscule laisse les fichiers de code non executables.
find "$WORKSPACE_DIR" \! -perm -g+w -exec chmod g+rwX {} + 2>/dev/null || true
# Le setgid sur les dossiers : sans lui, ce qui nait dedans reprend le groupe
# de son createur et le trou se rouvre au fichier suivant.
find "$WORKSPACE_DIR" -type d \! -perm -g+s -exec chmod g+s {} + 2>/dev/null || true

# Ceinture et bretelles avec UMASK dans /etc/login.defs : couvre les shells
# de login et les shells interactifs, y compris quand un ~/.profile
# utilisateur reimpose un umask plus restrictif apres coup.
printf '%s\n' '# Genere par codelab-dev -- ecriture partagee du workspace.' 'umask 002' > "$UMASK_PROFILE"
chmod 644 "$UMASK_PROFILE"

# ------------------------------ Codex ------------------------------
#
# CODEX_HOME dans /workspace, seul dossier qui survit a une recreation du
# conteneur : sans lui, Codex range son auth.json sous /home/vscode et il
# faut refaire la connexion apres chaque mise a jour d'image. Le dossier est
# cree ici parce que Codex ne le cree pas lui-meme et refuse de demarrer si
# le chemin n'existe pas.
CODEX_HOME_DIR="${CODEX_HOME:-$WORKSPACE_DIR/.codex}"
mkdir -p "$CODEX_HOME_DIR"
chown "$SSH_USER" "$CODEX_HOME_DIR" 2>/dev/null || true
chgrp "$CODELAB_GROUP" "$CODEX_HOME_DIR" 2>/dev/null || true
chmod 2770 "$CODEX_HOME_DIR" 2>/dev/null || true

# CODEX SE CONNECTE AVEC UN COMPTE CHATGPT.
#
# Un agent de code envoie des dizaines de requetes par tache, chacune avec
# une vingtaine de milliers de jetons d'instructions : aucune part gratuite
# de fournisseur n'y suffit.
# L'abonnement ChatGPT inclut l'usage de Codex -- connexion une fois, par le
# bouton « Sign in » de l'extension ou « codex login » dans un terminal VS
# Code (qui transfere tout seul le port de retour). Le jeton est range dans
# $CODEX_HOME/auth.json.
#
# config.toml par defaut, ecrit une seule fois : jamais reecrit ensuite, les
# reglages faits a la main survivent aux redemarrages. Aucun fournisseur :
# celui d'OpenAI est le defaut de Codex, et le modele se choisit dans
# l'extension ou avec /model.
#
# "danger-full-access" est un choix, pas une negligence : sans lui Codex
# tente de s'isoler avec bubblewrap, qui exige des user namespaces
# indisponibles dans un conteneur non privilegie ("bwrap: No permissions to
# create a new namespace") et aucune commande ne s'execute. L'isolation est
# deja celle du conteneur ; en empiler une seconde ne fait que tout bloquer.
CODEX_CFG="$CODEX_HOME_DIR/config.toml"
if [ ! -f "$CODEX_CFG" ]; then
    cat > "$CODEX_CFG" <<CODEXCFG
# Ecrit une seule fois par codelab-dev -- modifiable librement.
sandbox_mode = "danger-full-access"
approval_policy = "on-request"
CODEXCFG
    chown "$SSH_USER" "$CODEX_CFG" 2>/dev/null || true
fi

# LE JETON CHATGPT N'EST LISIBLE QUE PAR vscode. Le dossier est partage avec
# le groupe codelab (le panneau, Dagster) : un auth.json en 0660 leur
# donnerait l'acces au compte ChatGPT.
[ -f "$CODEX_HOME_DIR/auth.json" ] && chmod 600 "$CODEX_HOME_DIR/auth.json" 2>/dev/null
[ -f "$CODEX_HOME_DIR/auth.json" ] && chown "$SSH_USER" "$CODEX_HOME_DIR/auth.json" 2>/dev/null
true

# ~/.codex vers CODEX_HOME. CODEX_HOME n'est pose que par le profil de
# session : un Codex lance sans passer par lui -- l'extension VS Code, un
# script -- cherchait sa configuration dans ~/.codex, ne trouvait rien, et
# redemandait la connexion.
if [ ! -e /home/vscode/.codex ]; then
    ln -s "$CODEX_HOME_DIR" /home/vscode/.codex 2>/dev/null || true
    chown -h vscode:vscode /home/vscode/.codex 2>/dev/null || true
fi

{
    echo '# Genere par codelab-dev -- environnement Codex.'
    echo "export CODEX_HOME=$CODEX_HOME_DIR"
} > "$CODEX_PROFILE"
chmod 644 "$CODEX_PROFILE"

# --------------------------- Claude Code ---------------------------
#
# Vecu : « je n'arrive pas a me connecter. Claude Code bug constamment ».
# Claude Code range sa connexion et ses reglages dans ~/.claude et
# ~/.claude.json, sous /home/vscode : un dossier de l'IMAGE, efface a chaque
# « compose pull ». Apres chaque mise a jour, il fallait se reconnecter, et
# une session ouverte perdait ses reglages en cours de route.
#
# Meme remede que Codex : CLAUDE_CONFIG_DIR dans /workspace, le seul dossier
# qui survit a une recreation, et des liens depuis ~ pour ce qui demarre
# sans passer par le profil de session (l'extension VS Code, un script).
#
# 0700, pas 2770 comme le dossier de Codex : il ne contient que des donnees
# du compte vscode, dont le jeton de connexion (.credentials.json), et ni le
# panneau ni Dagster n'ont a y lire.
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$WORKSPACE_DIR/.claude-code}"
mkdir -p "$CLAUDE_DIR"
chown "$SSH_USER" "$CLAUDE_DIR" 2>/dev/null || true
chmod 700 "$CLAUDE_DIR" 2>/dev/null || true

# ~/.claude (dossier) et ~/.claude.json (fichier) vers CLAUDE_DIR. Un vrai
# fichier ou dossier a leur place -- ecrit avant ce lien, ou un fichier que
# Claude Code a reecrit par renommage par-dessus le lien -- est d'abord
# recopie dans CLAUDE_DIR, jamais efface : il porte peut-etre la connexion.
lier_a_claude() {
    lien="$1"; cible="$2"
    if [ -e "$lien" ] && [ ! -L "$lien" ]; then
        if [ -d "$lien" ]; then
            cp -a "$lien/." "$cible/" 2>/dev/null || true
            rm -rf "$lien"
        else
            mv -f "$lien" "$cible" 2>/dev/null || true
        fi
    fi
    ln -sfn "$cible" "$lien" 2>/dev/null || true
    chown -h vscode:vscode "$lien" 2>/dev/null || true
}
lier_a_claude /home/vscode/.claude "$CLAUDE_DIR"
lier_a_claude /home/vscode/.claude.json "$CLAUDE_DIR/.claude.json"
find "$CLAUDE_DIR" ! -user "$SSH_USER" -exec chown -h "$SSH_USER" {} + 2>/dev/null || true

{
    echo '# Genere par codelab-dev -- environnement Claude Code.'
    echo "export CLAUDE_CONFIG_DIR=$CLAUDE_DIR"
} > "$CLAUDE_PROFILE"
chmod 644 "$CLAUDE_PROFILE"

# Manuel de l'environnement, lu par Codex comme instructions globales. Recopie
# a CHAQUE demarrage, contrairement au config.toml : ce fichier decrit la
# stack, pas les preferences de l'utilisateur, et une version perimee
# donnerait a l'agent des consignes fausses. Les consignes personnelles vont
# dans le AGENTS.md du projet, jamais ici.
#
# Toutes les versions de la CLI n'honorent pas ce niveau global : la commande
# "codelab create" et "codelab update" recopient le meme manuel dans le AGENTS.md d'un projet, ou il
# est lu a coup sur.
AGENTS_SOURCE=/usr/local/share/codelab/AGENTS.md
if [ -r "$AGENTS_SOURCE" ]; then
    cp -f "$AGENTS_SOURCE" "$CODEX_HOME_DIR/AGENTS.md"
    chown "$SSH_USER" "$CODEX_HOME_DIR/AGENTS.md" 2>/dev/null || true
    chmod 664 "$CODEX_HOME_DIR/AGENTS.md" 2>/dev/null || true
fi

# ------------------- le serveur VS Code, et ses droits -------------------
#
# Le dossier est monte depuis l'hote, donc CREE PAR DOCKER EN ROOT quand il
# n'existe pas encore. Remote-SSH s'y installe sous « vscode » : sans ce
# chown, la premiere connexion echoue sur un refus d'ecriture, et le message
# cote VS Code ne nomme ni le dossier ni le proprietaire.
#
# Seulement s'il n'appartient pas deja au bon compte : un chown -R sur des
# milliers de fichiers d'extensions couterait plusieurs secondes a chaque
# demarrage, pour ne rien changer.
VSCODE_SERVER_DIR=/home/vscode/.vscode-server
if [ -d "$VSCODE_SERVER_DIR" ]; then
    if [ "$(stat -c %U "$VSCODE_SERVER_DIR" 2>/dev/null)" != "$SSH_USER" ]; then
        chown -R "$SSH_USER:$SSH_USER" "$VSCODE_SERVER_DIR" 2>/dev/null \
            && echo "[codelab-dev] $VSCODE_SERVER_DIR rendu a $SSH_USER."
    fi
fi

# ------------------- les outils de la video, et leurs droits -------------------
#
# « codelab video » y installe Chromium, ffmpeg et Piper au premier tournage,
# sous le compte des sessions (voir « les outils de la video » dans
# dev/codelab). Monte depuis l'hote, le dossier est CREE PAR DOCKER EN ROOT :
# on le rend a ce compte, et lui seul.
# Le dossier seul, pas son contenu : ce que l'installation y range lui
# appartient deja, et un « chown -R » en root dans un dossier que le compte
# des sessions remplit suivrait ce qu'il y aurait pose. 755 : des
# executables que d'autres comptes ne doivent pas pouvoir remplacer.
OUTILS_VIDEO_DIR=/opt/codelab/outils-video
if [ -d "$OUTILS_VIDEO_DIR" ] && [ ! -L "$OUTILS_VIDEO_DIR" ]; then
    if [ "$(stat -c %U "$OUTILS_VIDEO_DIR" 2>/dev/null)" != "$SSH_USER" ]; then
        chown "$SSH_USER:$SSH_USER" "$OUTILS_VIDEO_DIR" 2>/dev/null \
            && chmod 755 "$OUTILS_VIDEO_DIR" \
            && echo "[codelab-dev] $OUTILS_VIDEO_DIR rendu a $SSH_USER."
    fi
fi

# ------------------ le serveur VS Code, sans ses vieilles versions ------------------
#
# Vecu : 3,5 Go dans vscode-server sur un disque plein. A chaque mise a jour
# de VS Code, Remote-SSH installe un nouveau serveur a cote des anciens ; a
# chaque mise a jour d'une extension, l'ancienne version reste. Claude Code et
# Codex embarquent chacun leurs propres programmes (100 a 200 Mo par version)
# et changent de version presque chaque semaine.
#
# Au demarrage du poste -- avant sshd, donc avant tout serveur VS Code --, sous
# le compte des sessions (runuser) :
#   - les serveurs (cli/servers/*, et l'ancienne forme bin/*) : les
#     VSCODE_SERVEURS_GARDES plus recemment utilises restent (deux postes de
#     travail peuvent avoir deux versions de VS Code), les autres partent. Un
#     serveur retire se reinstalle a la connexion suivante, en une minute ;
#   - les extensions : seules restent celles qu'extensions.json, le registre
#     de VS Code, nomme. Sans registre lisible, ou vide, rien n'est retire ;
#     un dossier qui n'a pas la forme d'une extension non plus ;
#   - data/CachedExtensionVSIXs, les paquets deja installes, et les journaux
#     de session de plus de VSCODE_JOURNAUX_JOURS jours.
# Aucun lien n'est suivi. Rien d'autre n'est touche : les reglages
# (data/Machine), l'etat des extensions et leurs donnees restent.
VSCODE_SERVEURS_GARDES=2
VSCODE_JOURNAUX_JOURS=7
alleger_le_serveur_vscode() {
    runuser -u "$SSH_USER" -- env CODELAB_GARDES="$VSCODE_SERVEURS_GARDES" \
        CODELAB_JOURS="$VSCODE_JOURNAUX_JOURS" python3 - "$VSCODE_SERVER_DIR" <<'PYALLEGER'
import json, os, re, shutil, sys, time
racine = sys.argv[1]
gardes = int(os.environ.get("CODELAB_GARDES") or 2)
jours = int(os.environ.get("CODELAB_JOURS") or 7)
EXTENSION = re.compile(r"^[a-z0-9][a-z0-9-]*\.[a-z0-9][a-z0-9-]*-\d+\.\d+", re.I)
libere, serveurs, extensions = 0, 0, 0


def dossiers(chemin):
    try:
        return [e for e in os.scandir(chemin) if e.is_dir(follow_symlinks=False)]
    except OSError:
        return []


def taille(chemin):
    total = 0
    for haut, _, fichiers in os.walk(chemin):
        for f in fichiers:
            try:
                total += os.lstat(os.path.join(haut, f)).st_size
            except OSError:
                pass
    return total


def retirer(chemin):
    global libere
    libere += taille(chemin)
    shutil.rmtree(chemin, ignore_errors=True)


def recent(entree):
    """La derniere trace d'usage : le dossier ou l'un de ses fichiers (un
    serveur ecrit son journal et son pid a chaque lancement)."""
    dates = [entree.stat(follow_symlinks=False).st_mtime]
    try:
        dates += [e.stat(follow_symlinks=False).st_mtime for e in os.scandir(entree.path)]
    except OSError:
        pass
    return max(dates)


for parent in (os.path.join(racine, "cli", "servers"), os.path.join(racine, "bin")):
    for vieux in sorted(dossiers(parent), key=recent, reverse=True)[gardes:]:
        retirer(vieux.path)
        serveurs += 1

registre = os.path.join(racine, "extensions", "extensions.json")
try:
    with open(registre, encoding="utf-8") as f:
        connues = {str(e.get("relativeLocation") or "") for e in json.load(f) if isinstance(e, dict)}
except (OSError, ValueError, TypeError, AttributeError):
    connues = set()
connues.discard("")
if connues:
    for e in dossiers(os.path.join(racine, "extensions")):
        if EXTENSION.match(e.name) and e.name not in connues:
            retirer(e.path)
            extensions += 1

for e in dossiers(os.path.join(racine, "data", "CachedExtensionVSIXs")):
    retirer(e.path)
try:
    for e in os.scandir(os.path.join(racine, "data", "CachedExtensionVSIXs")):
        if e.is_file(follow_symlinks=False):
            libere += e.stat(follow_symlinks=False).st_size
            os.unlink(e.path)
except OSError:
    pass
limite = time.time() - jours * 86400
for e in dossiers(os.path.join(racine, "data", "logs")):
    if e.stat(follow_symlinks=False).st_mtime < limite:
        retirer(e.path)

if libere:
    print(f"[codelab-dev] VS Code : {serveurs} ancien(s) serveur(s), {extensions} ancienne(s) "
          f"version(s) d'extension retire(s), {libere // (1024 * 1024)} Mo liberes.")
PYALLEGER
}
if [ -d "$VSCODE_SERVER_DIR" ]; then
    alleger_le_serveur_vscode || true
fi

# ------------------ les extensions VS Code du poste ------------------
#
# Des extensions font partie du poste : parcourir les bases, lancer une
# requete, lire un schema, sans quitter VS Code.
#   - Database Client (cweijan.vscode-database-client2), qui parle
#     nativement a Postgres et Redis, mais range ses connexions sur le poste
#     de travail : elles se creent a la main ;
#   - Database Client JDBC (cweijan.dbclient-jdbc), pour les autres bases.
# D'autres s'ajoutent ici, separees par des espaces (CODELAB_VSCODE_EXTENSIONS
# dans le compose ; vide pour n'en installer aucune).
#
# DEUX MECANISMES, parce qu'aucun ne suffit seul :
#
#   1. l'INSTALLATION sur le serveur VS Code de ce conteneur. Le serveur
#      n'existe qu'apres la premiere connexion Remote-SSH -- c'est VS Code
#      qui le depose, a la version du poste. Un guetteur en tache de fond
#      attend donc qu'il apparaisse, puis installe ce qui manque. Le dossier
#      est monte depuis l'hote : une extension installee survit aux mises a
#      jour d'image, et une extension deja la n'est pas retelechargee.
#   2. la RECOMMANDATION dans /workspace/.vscode/extensions.json, pour
#      qu'un poste qui ouvre le dossier la propose meme si l'installation
#      automatique n'a pas pu se faire (pas de reseau, serveur neuf).
VSCODE_EXTENSIONS="${CODELAB_VSCODE_EXTENSIONS-cweijan.vscode-database-client2 cweijan.dbclient-jdbc}"
# Recommandees par une version precedente et retirees depuis : elles partent
# de extensions.json. Rien n'est desinstalle -- une extension deja installee se
# retire d'un clic, et c'est a son utilisateur de le decider.
#   - ms-ossdata.vscode-pgsql, remplacee par SQLTools ;
#   - SQLTools (mtxr.sqltools, mtxr.sqltools-driver-pg), retiree a son tour.
#     Vecu : « Retire l'extension SQL Tools des extensions VSCode ». Ses
#     connexions partent aussi (voir oublier_les_connexions_sqltools).
VSCODE_EXTENSIONS_RETIREES="ms-ossdata.vscode-pgsql mtxr.sqltools mtxr.sqltools-driver-pg"

if [ -n "$VSCODE_EXTENSIONS" ]; then
CODELAB_RETIREES="$VSCODE_EXTENSIONS_RETIREES" \
python3 - "$WORKSPACE_DIR/.vscode/extensions.json" $VSCODE_EXTENSIONS <<'PYRECO' || true
import json, os, sys
chemin, voulues = sys.argv[1], sys.argv[2:]
retirees = {e.lower() for e in os.environ.get("CODELAB_RETIREES", "").split()} \
    - {e.lower() for e in voulues}
contenu = {}
if os.path.exists(chemin):
    try:
        with open(chemin, encoding="utf-8") as f:
            contenu = json.load(f)
    except (OSError, ValueError):
        # Un fichier avec des commentaires (JSONC, ce que VS Code accepte)
        # ou ecrit a la main d'une autre facon : on n'y touche pas.
        sys.exit(0)
    if not isinstance(contenu, dict):
        sys.exit(0)
reco = contenu.get("recommendations")
if not isinstance(reco, list):
    reco = []
gardees = [r for r in reco if str(r).lower() not in retirees]
manquantes = [e for e in voulues if e.lower() not in {str(r).lower() for r in gardees}]
if not manquantes and len(gardees) == len(reco):
    sys.exit(0)
contenu["recommendations"] = gardees + manquantes
os.makedirs(os.path.dirname(chemin), exist_ok=True)
with open(chemin, "w", encoding="utf-8") as f:
    json.dump(contenu, f, indent=2)
    f.write("\n")
print(f"[codelab-dev] {chemin} : recommandations mises a jour.")
PYRECO
chown -R "$SSH_USER" "$WORKSPACE_DIR/.vscode" 2>/dev/null || true
fi

# LES CONNEXIONS QUE SQLTOOLS TENAIT. Une version precedente declarait chaque
# base de projet dans les reglages de la machine (data/Machine/settings.json,
# groupe « CodeLab »), MOT DE PASSE COMPRIS. SQLTools retire, ces mots de passe
# n'y servent plus a rien : le groupe « CodeLab » part, une connexion ajoutee
# a la main reste. Meme prudence que regler_vscode_pour_la_memoire, plus bas :
# sous le compte des sessions, en 0600, et un fichier a commentaires (JSONC)
# n'est pas touche. Rien a faire, rien n'est reecrit.
# Reprise d'une version precedente : pourra partir quand toutes les
# installations auront demarre une fois avec celle-ci.
oublier_les_connexions_sqltools() {
    runuser -u "$SSH_USER" -- python3 - "$VSCODE_SERVER_DIR/data/Machine/settings.json" <<'PYSQLTOOLS'
import json, os, sys
chemin = sys.argv[1]
try:
    with open(chemin, encoding="utf-8") as f:
        reglages = json.loads(f.read() or "{}")
except (OSError, ValueError):
    sys.exit(0)                         # absent, JSONC ou illisible : rien a faire
if not isinstance(reglages, dict) or not isinstance(reglages.get("sqltools.connections"), list):
    sys.exit(0)
avant = reglages["sqltools.connections"]
gardees = [c for c in avant if not (isinstance(c, dict) and c.get("group") == "CodeLab")]
if len(gardees) == len(avant):
    sys.exit(0)
if gardees:
    reglages["sqltools.connections"] = gardees
else:
    del reglages["sqltools.connections"]
tmp = chemin + ".codelab"
with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
    json.dump(reglages, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.chmod(tmp, 0o600)
os.replace(tmp, chemin)
print(f"[codelab-dev] VS Code : {len(avant) - len(gardees)} connexion(s) SQLTools de CodeLab "
      "retiree(s) des reglages.")
PYSQLTOOLS
}
if [ -d "$VSCODE_SERVER_DIR" ]; then
    oublier_les_connexions_sqltools || true
fi

# Le binaire du serveur VS Code : l'emplacement a change entre versions.
cli_vscode() {
    for cli in "$VSCODE_SERVER_DIR"/cli/servers/*/server/bin/code-server \
               "$VSCODE_SERVER_DIR"/bin/*/bin/code-server; do
        if [ -x "$cli" ]; then echo "$cli"; fi
    done
    return 0
}

installer_les_extensions() {
    for cli in $(cli_vscode); do
        for ext in $VSCODE_EXTENSIONS; do
            ext_min=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')
            # Deja installee (le dossier porte l'identifiant en minuscules,
            # suivi de la version) : rien a faire, rien a telecharger.
            if ls -d "$VSCODE_SERVER_DIR/extensions/$ext_min-"* >/dev/null 2>&1; then
                continue
            fi
            # Un echec recent (pas de reseau) : on reessaie dans une heure,
            # pas a chaque minute.
            echec="/tmp/codelab-extension-echec-$ext_min"
            if [ -n "$(find "$echec" -mmin -60 2>/dev/null)" ]; then
                continue
            fi
            if runuser -u "$SSH_USER" -- env HOME="/home/$SSH_USER" \
                   "$cli" --install-extension "$ext" >/dev/null 2>&1; then
                echo "[codelab-dev] extension VS Code $ext installee."
                rm -f "$echec"
            else
                echo "[codelab-dev] extension VS Code $ext : installation" \
                     "impossible, nouvel essai dans une heure."
                touch "$echec"
            fi
        done
    done
}

if [ -n "$VSCODE_EXTENSIONS" ]; then
    ( while :; do installer_les_extensions || true; sleep 60; done ) &
fi

# ------------------ VS Code plus leger, et la memoire guettee ------------------
#
# Vecu : « VSCode plante sans arret, je ne peux pas utiliser claude code
# correctement !!! ». Le serveur VS Code, son hote d'extensions, les serveurs
# de langage et les agents tiennent sous le plafond du conteneur (mem_limit,
# 2560 Mo) ; Claude Code seul en prend environ 470 (mesure : VmRSS du
# processus « claude »). Au plafond, le noyau tue un processus -- souvent
# l'hote d'extensions ou l'agent -- et VS Code se contente de redemarrer.
#
# 1. LES REGLAGES DE LA MACHINE (data/Machine/settings.json du serveur VS
#    Code : ils valent pour tout dossier ouvert sur ce poste). Seulement les
#    cles ABSENTES : un reglage que l'utilisateur a pose n'est jamais change,
#    et un fichier a commentaires (JSONC) n'est pas touche.
#    - files.watcherExclude : les dossiers que personne n'edite a la main ne
#      sont plus surveilles. Surtout .claude-code et .codex, sous /workspace :
#      les agents y ecrivent leurs conversations a chaque message, et chaque
#      ecriture reveillait la surveillance des fichiers et l'hote
#      d'extensions. Et node_modules, les environnements Python, vendor ;
#    - search.exclude : les memes, pour que « Rechercher » ne parcoure pas des
#      megaoctets de conversations ;
#    - typescript.tsserver.maxTsServerMemory : 768 Mo au lieu de 3 072. Au-dela
#      VS Code relance le seul serveur TypeScript ; sans borne, il pouvait
#      grossir jusqu'au plafond du conteneur et faire tuer autre chose.
#    Ecrit sous le compte des sessions (runuser), en 0600 : des reglages
#    peuvent porter des secrets (une version precedente y ecrivait les
#    comptes des bases, voir oublier_les_connexions_sqltools).
# 2. LE GUETTEUR (« codelab memory --guetter », sous le compte des sessions :
#    il ne fait que lire /sys et /proc) : chaque processus tue faute de
#    memoire s'ecrit dans « docker logs codelab-dev », avec les plus gros
#    consommateurs, et dans /workspace/.codelab/poste-memoire.json, que lit le
#    diagnostic du panneau.
# ESSAYE ET ECARTE : remonter mem_limit au-dela du tiers de la machine visee
# (docker-compose.yml, et un test) -- le panneau doit rester joignable quand
# le poste s'emballe. Le plafond suit la machine : 1280 Mo pour 4 Go, puis
# 2560 Mo et 4096 processus pour 8 Go. Sur une machine plus grande,
# INCIDENTS.md dit comment le remonter.
regler_vscode_pour_la_memoire() {
    runuser -u "$SSH_USER" -- python3 - "$VSCODE_SERVER_DIR/data/Machine/settings.json" <<'PYVSCODE'
import json, os, sys
chemin = sys.argv[1]
LOURDS = ["**/.claude-code/**", "**/.codex/**", "**/node_modules/**", "**/.venv/**",
          "**/.dagster-venv/**", "**/vendor/**", "**/__pycache__/**"]
VOULUS = {
    # Les valeurs par defaut de VS Code d'abord : poser la cle ne doit pas les
    # perdre, quelle que soit la facon dont la version fusionne les objets.
    "files.watcherExclude": dict({"**/.git/objects/**": True, "**/.git/subtree-cache/**": True,
                                  "**/.hg/store/**": True},
                                 **{motif: True for motif in LOURDS}),
    "search.exclude": dict({"**/node_modules": True, "**/bower_components": True,
                            "**/*.code-search": True},
                           **{motif: True for motif in LOURDS}),
    "typescript.tsserver.maxTsServerMemory": 768,
}
reglages = {}
if os.path.exists(chemin):
    try:
        with open(chemin, encoding="utf-8") as f:
            texte = f.read()
        reglages = json.loads(texte) if texte.strip() else {}
    except (OSError, ValueError):
        sys.exit(0)                     # JSONC ou illisible : laisse tel quel
    if not isinstance(reglages, dict):
        sys.exit(0)
manquants = [cle for cle in VOULUS if cle not in reglages]
if not manquants:
    sys.exit(0)
for cle in manquants:
    reglages[cle] = VOULUS[cle]
os.makedirs(os.path.dirname(chemin), exist_ok=True)
tmp = chemin + ".codelab"
with open(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w", encoding="utf-8") as f:
    json.dump(reglages, f, indent=2, ensure_ascii=False)
    f.write("\n")
os.chmod(tmp, 0o600)
os.replace(tmp, chemin)
print("[codelab-dev] VS Code : " + ", ".join(manquants) + " regle(s) pour la memoire.")
PYVSCODE
}
regler_vscode_pour_la_memoire || true

runuser -u "$SSH_USER" -- env HOME="/home/$SSH_USER" \
    CODELAB_MEMOIRE_ETAT="$WORKSPACE_DIR/.codelab/poste-memoire.json" \
    codelab memory --guetter &



# ------------------------------- git -------------------------------
#
# LE .gitconfig VIT DANS /workspace/.codelab/gitconfig, ~/.gitconfig n'est
# qu'un lien vers lui. /home est recree a partir de l'image a chaque mise a
# jour : un « git config --global » (user.name, user.email, alias...) y
# disparaissait a chaque « compose pull », sans que rien ne le signale.
# /workspace est le seul dossier qui survit -- c'est la que Codex range deja
# sa configuration, pour la meme raison. git suit le lien en ecriture comme
# en lecture : « git config --global » continue de marcher tel quel.
#
# Un .gitconfig ordinaire trouve dans /home (un conteneur redemarre dont le
# lien a ete remplace) est repris s'il n'y a rien encore dans /workspace, et
# mis de cote sinon -- jamais efface : « ln -sfn » l'ecraserait sans un mot.
#
# Le fichier d'amorce est ecrit UNE SEULE FOIS : comme le config.toml de
# Codex, il n'est jamais reecrit ensuite.
#
# CE FICHIER NE PORTE AUCUN SECRET, ET N'EN DOIT JAMAIS PORTER : il est dans
# /workspace, lisible par l'agent de developpement, par Dagster et par
# app-manager. L'identite (user.name, user.email) y a sa place -- elle est
# ecrite dans chaque commit de toute facon --, un jeton ou un
# « credential.helper store » non.
#
#   - Pas de user.name ni de user.email a l'amorce : personne ici ne sait qui
#     vous etes, et une valeur inventee signerait vos commits d'un faux nom.
#     Sans eux, git refuse de commiter avec un message qui dit exactement
#     quoi taper.
#   - Pas de credential helper, pas de jeton. Pour pousser vers GitHub,
#     apportez votre agent SSH avec vous :
#
#         ssh -A -p 2222 vscode@l-hote
#
#     Les cles restent sur votre poste, la session les emprunte, et
#     l'emprunt s'arrete avec elle. Un jeton depose dans /workspace, lui,
#     resterait lisible par tout ce qui tourne en "vscode" -- dont l'agent
#     de developpement -- et par Dagster et app-manager, qui montent le meme
#     dossier.
#
# safe.directory = * demande une explication, parce que c'est large.
# /workspace est ecrit par trois services aux identites differentes (voir
# plus haut) : un depot dont le .git appartient a root fait refuser git avec
# "dubious ownership". La propriete mixte est ici VOULUE par l'architecture,
# pas un accident a signaler. Ce reglage est acceptable parce que ce
# conteneur est dedie et ne porte qu'un seul utilisateur humain ; il ne le
# serait pas sur une machine partagee, ou il revient a faire confiance aux
# depots des autres.
GITCONFIG="$WORKSPACE_DIR/.codelab/gitconfig"
mkdir -p "$(dirname "$GITCONFIG")"
if [ -f "$GITCONFIG_LIEN" ] && [ ! -L "$GITCONFIG_LIEN" ]; then
    if [ ! -e "$GITCONFIG" ]; then
        mv "$GITCONFIG_LIEN" "$GITCONFIG" \
            && echo "[codelab-dev] ~/.gitconfig repris dans $GITCONFIG."
    else
        mv "$GITCONFIG_LIEN" "$GITCONFIG_LIEN.avant-codelab" \
            && echo "[codelab-dev] ~/.gitconfig mis de cote ($GITCONFIG_LIEN.avant-codelab) :" \
                    "$GITCONFIG existe deja."
    fi
fi
if [ ! -f "$GITCONFIG" ]; then
    cat > "$GITCONFIG" <<'GITCFG'
# Ecrit une seule fois par codelab-dev -- modifiable librement, mais jamais
# de secret ici : ce fichier est dans /workspace. Voir dev/entrypoint.sh.
[init]
	defaultBranch = main
[pull]
	rebase = false
[safe]
	directory = *
GITCFG
fi
chown "$SSH_USER" "$GITCONFIG" 2>/dev/null || true
chgrp "$CODELAB_GROUP" "$GITCONFIG" 2>/dev/null || true
chmod 644 "$GITCONFIG" 2>/dev/null || true
ln -sfn "$GITCONFIG" "$GITCONFIG_LIEN" 2>/dev/null || true
chown -h "$SSH_USER" "$GITCONFIG_LIEN" 2>/dev/null || true


# ------------------------------ cles SSH ------------------------------

mkdir -p "$HOST_KEYS_DIR"
# Droits differencies, et c'est LE point delicat de ce fichier : sshd lit les
# cles hote en root, mais il ouvre authorized_keys apres avoir pris l'uid de
# l'utilisateur cible (temporarily_use_uid). Un dossier 700 root:root donne
# donc "Could not open user 'vscode' authorized keys: Permission denied", et
# un refus cote client reduit a "Permission denied (publickey)", sans autre
# explication. Le dossier doit rester traversable par cet utilisateur.
chmod 755 "$SSH_DIR"
chmod 700 "$HOST_KEYS_DIR"

# Cles hote : generees une seule fois, jamais regenerees ensuite. C'est ce
# qui garantit que l'empreinte du serveur ne change pas d'une recreation de
# conteneur a l'autre (sinon VS Code Remote-SSH echoue en
# MitmPortForwardingDisabled et ssh refuse la connexion).
#
# La condition n'est PAS "le fichier existe" mais "le fichier est une cle
# valide" : un fichier de taille nulle ou tronque -- copie interrompue,
# disque plein, ecriture coupee par un arret brutal -- passerait le test
# d'existence, ferait echouer le demarrage de sshd, et l'on repartirait
# alors sur des cles neuves, c'est-a-dire sur une empreinte modifiee.
for t in rsa ecdsa ed25519; do
    key="$HOST_KEYS_DIR/ssh_host_${t}_key"
    if [ -f "$key" ] && ssh-keygen -lf "$key" >/dev/null 2>&1; then
        continue
    fi
    if [ -e "$key" ]; then
        echo "[codelab-dev] cle hote $t illisible ou corrompue : regeneration" \
             "(l'empreinte de cette cle change)."
        rm -f "$key" "$key.pub"
    fi
    ssh-keygen -q -t "$t" -f "$key" -N ''
    echo "[codelab-dev] cle hote $t generee dans $HOST_KEYS_DIR."
done

# Droits refaits a chaque demarrage, sur le volume ET sur les copies. Un
# bind mount peut ressortir les fichiers avec les droits de l'hote : sshd
# refuse de demarrer sur une cle privee lisible par d'autres, et un
# redemarrage rate ici se solderait par des cles neuves au boot suivant.
chown root:root "$HOST_KEYS_DIR"/ssh_host_*_key "$HOST_KEYS_DIR"/ssh_host_*_key.pub 2>/dev/null || true
chmod 600 "$HOST_KEYS_DIR"/ssh_host_*_key
chmod 644 "$HOST_KEYS_DIR"/ssh_host_*_key.pub
cp -f "$HOST_KEYS_DIR"/ssh_host_*_key "$HOST_KEYS_DIR"/ssh_host_*_key.pub /etc/ssh/
chmod 600 /etc/ssh/ssh_host_*_key
chmod 644 /etc/ssh/ssh_host_*_key.pub

# ----------------------- cles autorisees par machine -----------------------
#
# authorized_keys.d/ contient un fichier "<nom>.pub" par ordinateur autorise.
# authorized_keys est DERIVE : reconstruit ici a chaque demarrage comme
# l'union de ce dossier. Ajouter une machine, c'est deposer un fichier ; en
# retirer une, c'est en supprimer un. Rien n'est jamais perdu implicitement.
#
# Une cle ecrite directement dans authorized_keys (a la main depuis l'hote,
# ou par une version anterieure de cette image) n'est pas ignoree :
# elle est recuperee dans authorized_keys.d/manuel.pub avant reconstruction.
# Le vieux geste continue donc de fonctionner.

# Identite d'une cle : son type et son corps base64, sans le commentaire.
# Deux lignes qui ne different que par le commentaire ("... lucas@portable"
# vs "... lucas@mac") sont la MEME cle ; sans cette normalisation elles
# s'accumuleraient toutes les deux.
# Une cle se depose souvent a la main : copiee depuis un editeur, collee
# avec printf, venue de Windows. Vecu : « Permission denied (publickey) »,
# un MacBookAir-Lucas.pub bien la, et « AUCUNE cle autorisee » au
# demarrage : le fichier n'avait pas de retour a la ligne final, et
# « read » abandonne la derniere ligne qui n'en a pas. Les deux boucles
# ci-dessous lisent donc cette derniere ligne (|| [ -n "$line" ]), et
# retirent le retour chariot d'une fin de ligne Windows (CR), que sshd
# prendrait pour une partie de la cle.
CR="$(printf '\r')"

key_ids() {
    awk '{ sub(/\r$/, ""); for (i = 1; i <= NF; i++) if ($i ~ /^(ssh-|ecdsa-|sk-)/) { print $i " " $(i+1); next } }' "$@" 2>/dev/null
}

sync_authorized_keys() {
    mkdir -p "$KEYS_D"
    chmod 755 "$KEYS_D"

    known="$(key_ids "$KEYS_D"/*.pub)"

    # 1. Recuperation des lignes ecrites directement dans authorized_keys.
    if [ -s "$AUTHORIZED_KEYS" ]; then
        recovered=0
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%"$CR"}"
            case "$line" in ''|\#*) continue ;; esac
            id="$(printf '%s\n' "$line" | key_ids)"
            [ -n "$id" ] || continue
            if printf '%s\n' "$known" | grep -qxF "$id"; then continue; fi
            if [ -f "$DERIVED_SNAPSHOT" ] && grep -qxF "$id" "$DERIVED_SNAPSHOT"; then continue; fi
            printf '%s\n' "$line" >> "$KEYS_D/manuel.pub"
            recovered=$((recovered + 1))
        done < "$AUTHORIZED_KEYS"
        if [ "$recovered" -gt 0 ]; then
            echo "[codelab-dev] $recovered cle(s) ecrite(s) a la main recuperee(s) dans manuel.pub."
            known="$(key_ids "$KEYS_D"/*.pub)"
        fi
    fi

    # 2. Reconstruction. Ecriture dans un temporaire puis deplacement : sshd
    #    ne doit jamais tomber sur un authorized_keys tronque, ce qui
    #    refuserait toutes les connexions pendant l'ecriture.
    tmp="$AUTHORIZED_KEYS.tmp.$$"
    snap="$DERIVED_SNAPSHOT.tmp.$$"
    : > "$snap"
    {
        echo "# Fichier DERIVE, reconstruit a chaque demarrage de codelab-dev."
        echo "# Ne pas editer ici : deposer un fichier <machine>.pub dans"
        echo "# authorized_keys.d/, puis redemarrer le conteneur. Une ligne"
        echo "# ajoutee malgre tout ici n'est pas perdue : elle est recuperee"
        echo "# dans authorized_keys.d/manuel.pub au demarrage suivant."
    } > "$tmp"

    count=0
    for f in "$KEYS_D"/*.pub; do
        [ -f "$f" ] || continue
        name="$(basename "$f" .pub)"
        while IFS= read -r line || [ -n "$line" ]; do
            line="${line%"$CR"}"
            case "$line" in ''|\#*) continue ;; esac
            id="$(printf '%s\n' "$line" | key_ids)"
            [ -n "$id" ] || continue
            if grep -qxF "$id" "$snap"; then continue; fi
            printf '%s\n' "$id" >> "$snap"
            echo "# $name" >> "$tmp"
            printf '%s\n' "$line" >> "$tmp"
            count=$((count + 1))
        done < "$f"
    done

    mv "$snap" "$DERIVED_SNAPSHOT"
    chmod 600 "$DERIVED_SNAPSHOT"
    mv "$tmp" "$AUTHORIZED_KEYS"
    # Refaits a chaque demarrage : un fichier depose depuis l'hote appartient
    # a root, et sshd (StrictModes) refuse alors de le lire pour le compte de
    # l'utilisateur.
    chown "$SSH_USER:$SSH_USER" "$AUTHORIZED_KEYS" 2>/dev/null || true
    chmod 600 "$AUTHORIZED_KEYS"

    if [ "$count" -eq 0 ]; then
        echo "[codelab-dev] AUCUNE cle autorisee -- aucune connexion SSH ne sera possible."
        echo "[codelab-dev] Deposer une cle publique dans $KEYS_D/<machine>.pub"
        echo "[codelab-dev] (cote hote : .../config/ssh/authorized_keys.d/), puis redemarrer ce conteneur."
    else
        echo "[codelab-dev] $count cle(s) autorisee(s) depuis $KEYS_D."
    fi
}

# Non fatal : une erreur ici doit laisser sshd demarrer avec le fichier
# precedent plutot que couper l'acces au conteneur.
sync_authorized_keys || echo "[codelab-dev] reconstruction des cles autorisees en echec :" \
    "authorized_keys reste tel quel."

# Pose la directive au demarrage plutot qu'au build : le chemin vient de
# CODELAB_SSH_DIR, sshd et l'entrypoint ne peuvent donc pas diverger.
sed -i '/^AuthorizedKeysFile /d' /etc/ssh/sshd_config
echo "AuthorizedKeysFile $AUTHORIZED_KEYS" >> /etc/ssh/sshd_config

# ---------------------- identifiants Postgres et Redis ----------------------

# Tout ce bloc est une commodite : il pre-remplit PGHOST/PGPASSWORD/... dans
# les shells SSH. Il est appele plus bas de maniere non fatale -- une erreur
# ici ne doit jamais empecher sshd de demarrer, sinon une base indisponible
# couperait aussi l'acces SSH, c'est-a-dire le moyen d'aller la reparer.
configure_pg_profile() {

# Attente bornee : 30 s suffisent largement a codelab-postgres pour ecrire son
# bloc, et si le fichier n'arrive jamais on demarre quand meme sans PGPASSWORD.
for _ in $(seq 1 30); do
    if [ -r "$ENV_FILE" ] && grep -q '^POSTGRES_PASSWORD=' "$ENV_FILE" \
       && grep -q '^REDIS_PASSWORD=' "$ENV_FILE"; then
        break
    fi
    sleep 1
done

PG_PASSWORD=""
if [ -r "$ENV_FILE" ]; then
    # tail : la derniere occurrence fait autorite (bloc reecrit en fin de fichier).
    PG_PASSWORD="$(sed -n 's/^POSTGRES_PASSWORD=//p' "$ENV_FILE" | tail -n 1)"
fi
# Redis, meme logique : REDIS_URL pour le code lance depuis une session, et
# REDISCLI_AUTH pour que "redis-cli -h codelab-redis" s'authentifie sans
# mettre le mot de passe sur la ligne de commande. Absent si codelab-redis
# n'a pas encore ecrit son bloc : le prochain redemarrage le reprendra.
REDIS_PASSWORD=""
REDIS_URL=""
if [ -r "$ENV_FILE" ]; then
    REDIS_PASSWORD="$(sed -n 's/^REDIS_PASSWORD=//p' "$ENV_FILE" | tail -n 1)"
    REDIS_URL="$(sed -n 's/^REDIS_URL=//p' "$ENV_FILE" | tail -n 1)"
fi
if [ -z "$PG_PASSWORD" ]; then
    echo "[codelab-dev] POSTGRES_PASSWORD introuvable dans $ENV_FILE :" \
         "les shells SSH demarreront sans PGPASSWORD."
fi

{
    echo '# Genere par codelab-dev au demarrage -- ne pas editer.'
    if [ -n "${PGHOST:-}" ]; then echo "export PGHOST=$(printf '%q' "$PGHOST")"; fi
    if [ -n "${PGPORT:-}" ]; then echo "export PGPORT=$(printf '%q' "$PGPORT")"; fi
    # PAS le compte administrateur de Postgres : il entre dans toutes les
    # bases. Le shell recoit celui du projet ou il se trouve (le crochet
    # ci-dessous) ; le mot de passe administrateur reste au gardien des
    # bases, un processus root que les sessions ne peuvent pas lire.
    echo ". $BASES_DU_DOSSIER"
    if [ -n "$REDIS_PASSWORD" ]; then
        echo "export REDISCLI_AUTH=$(printf '%q' "$REDIS_PASSWORD")"
        echo "export REDIS_URL=$(printf '%q' "$REDIS_URL")"
    fi
} > "$PROFILE"
chmod 644 "$PROFILE"

# Une seule ligne de source, ajoutee une fois. L'ancienne version concatenait
# le contenu du profil dans .bashrc a chaque demarrage : le fichier grossissait
# d'un jeu d'exports a chaque "docker restart".
touch "$BASHRC"
for f in "$UMASK_PROFILE" "$CODEX_PROFILE" "$CLAUDE_PROFILE" "$PROFILE"; do
    if ! grep -qxF ". $f" "$BASHRC"; then
        printf '\n. %s\n' "$f" >> "$BASHRC"
    fi
done
chown vscode:vscode "$BASHRC"

}

configure_pg_profile || echo "[codelab-dev] identifiants Postgres non pre-remplis" \
    "dans les shells SSH -- le service demarre quand meme."

# --------------------------- le gardien des bases ---------------------------
#
# UNE BASE, UN COMPTE. Le poste n'a plus le compte administrateur de Postgres
# (super-utilisateur : il entre partout). Ce processus root le garde pour
# lui -- les sessions tournent sous « vscode » et ne peuvent lire ni son
# environnement ni credentials.env -- et rend deux services :
#
#   1. LES COMPTES DES PROJETS. Pour chaque base de projet, son mot de passe
#      (derive de la cle, voir postgres/proteger-base.sql) va dans
#      ~/.codelab-bases, que lit le crochet des shells (le compte du projet
#      ou l'on se trouve, et lui seul). Au demarrage, toutes les cinq
#      minutes, et apres chaque creation. Ni la base
#      d'instance de Dagster, ni celle du panneau.
#   2. « codelab db <nom> ». Une session ne peut plus creer de base elle-meme :
#      elle depose une demande dans $BASES_DEMANDES, le gardien la cree avec
#      son compte (proteger-base.sql) et repond « fait » ou « erreur ».
#
# Les fichiers de l'utilisateur sont ecrits SOUS SON COMPTE (runuser) : root
# n'ecrit jamais dans un dossier qu'une session controle. Les reponses
# passent par un dossier a root, puis un rename : un lien pose a leur place
# par une session ne serait pas suivi.
BASES_DEMANDES=/run/codelab-bases
BASES_REPONSES=/run/codelab-bases-reponses
PROTEGER_SQL=/usr/local/share/codelab/proteger-base.sql
NOM_BASE_RE='^[A-Za-z][A-Za-z0-9_-]{0,62}$'

bases_admin_psql() {
    PGPASSWORD="$PG_PASSWORD" PGCONNECT_TIMEOUT=5 \
        psql -h "${PGHOST:-codelab-postgres}" -p "${PGPORT:-5432}" \
             -U "${PGUSER:-codelab}" -d "${CODELAB_INSTANCE_DB:-dagster}" "$@"
}

ecrire_les_bases_du_poste() {
    bases=$(bases_admin_psql -Atc "SELECT datname FROM pg_database
        WHERE NOT datistemplate AND datallowconn
          AND datname NOT IN ('${CODELAB_INSTANCE_DB:-dagster}', 'codelab', 'postgres',
                              'codelab_essai_restauration')
        ORDER BY datname" 2>/dev/null) || return 1
    for b in $bases; do
        printf '%s %s\n' "$b" "$(printf '%s' "$PG_PASSWORD:codelab-base:$b" | sha256sum | cut -c1-64)"
    done | runuser -u "$SSH_USER" -- sh -c 'umask 077
        cat > "$HOME/.codelab-bases.tmp" && mv -f "$HOME/.codelab-bases.tmp" "$HOME/.codelab-bases"' \
        || return 1
}

# LA CLE DES LAISSEZ-PASSER DE TOURNAGE (« codelab video », voir « le
# laissez-passer de tournage » dans le proxy du panneau). Recopiee pour la
# session, comme les comptes des bases : elle n'ouvre qu'une application a
# la fois, dix minutes, et jamais le panneau -- moins que ~/.codelab-bases,
# qui donne deja les donnees de chaque projet. Ecrite sous le compte de
# l'utilisateur (runuser), en 0600 ; retiree si le panneau n'en a plus.
ecrire_la_cle_de_tournage() {
    cle="$(sed -n 's/^APP_MANAGER_TOURNAGE_CLE=//p' "$ENV_FILE" 2>/dev/null | tail -n 1)"
    if [ -z "$cle" ]; then
        runuser -u "$SSH_USER" -- sh -c 'rm -f "$HOME/.codelab-tournage"' 2>/dev/null || true
        return 0
    fi
    printf '%s\n' "$cle" | runuser -u "$SSH_USER" -- sh -c 'umask 077
        cat > "$HOME/.codelab-tournage.tmp" && mv -f "$HOME/.codelab-tournage.tmp" "$HOME/.codelab-tournage"' \
        || return 1
}

repondre_demande() {
    nom="$1"; verdict="$2"; texte="$3"
    tmp=$(mktemp "$BASES_REPONSES/r.XXXXXX") || return 0
    printf '%s\n' "$texte" > "$tmp"
    chmod 644 "$tmp"
    rm -f "$BASES_DEMANDES/$nom.fait" "$BASES_DEMANDES/$nom.erreur"
    mv -f "$tmp" "$BASES_DEMANDES/$nom.$verdict"
    # La demande ne disparait qu'une fois la reponse posee : c'est ce que
    # « codelab db » attend pour la lire.
    rm -f "$BASES_DEMANDES/$nom.demande"
}

traiter_demande() {
    nom="$1"
    if ! printf '%s' "$nom" | grep -Eq "$NOM_BASE_RE"; then
        repondre_demande "$nom" erreur "nom invalide"; return 0
    fi
    case "$nom" in
        "${CODELAB_INSTANCE_DB:-dagster}"|dagster|codelab|postgres|codelab_essai_restauration)
            repondre_demande "$nom" erreur "\"$nom\" est une base de la stack CodeLab, pas un projet"
            return 0 ;;
    esac
    if err=$(CODELAB_BASE="$nom" CODELAB_CLE_BASES="$PG_PASSWORD" \
             CODELAB_SCHEMA="${CODELAB_PROJECT_SCHEMA:-dagster}" \
             bases_admin_psql -q -f "$PROTEGER_SQL" 2>&1 >/dev/null); then
        ecrire_les_bases_du_poste || true
        repondre_demande "$nom" fait "base \"$nom\" prete, avec son compte \"$nom\""
    else
        repondre_demande "$nom" erreur "$(printf '%s' "$err" | head -c 400)"
    fi
}

gardien_des_bases() {
    mkdir -p "$BASES_DEMANDES" "$BASES_REPONSES"
    # Les sessions deposent leurs demandes (groupe, ecriture) ; le sticky bit
    # les empeche d'effacer les reponses du gardien.
    chown root:"$SSH_USER" "$BASES_DEMANDES"; chmod 1770 "$BASES_DEMANDES"
    chown root:root "$BASES_REPONSES"; chmod 700 "$BASES_REPONSES"
    dernier=0
    while :; do
        for f in "$BASES_DEMANDES"/*.demande; do
            [ -e "$f" ] || continue
            nom=$(basename "$f" .demande)
            traiter_demande "$nom"
        done
        maintenant=$(date +%s)
        if [ $((maintenant - dernier)) -ge 300 ]; then
            # La cle aussi : le panneau la cree a son premier demarrage, qui
            # peut suivre celui du poste.
            ecrire_la_cle_de_tournage || true
            ecrire_les_bases_du_poste && dernier=$maintenant
        fi
        sleep 2
    done
}

ecrire_la_cle_de_tournage || true
if [ -n "${PG_PASSWORD:-}" ] && [ -r "$PROTEGER_SQL" ]; then
    gardien_des_bases &
fi

# ------------------------------- demarrage -------------------------------

mkdir -p /run/sshd
echo "[codelab-dev] pret -- SSH sur le port 22 (2222 depuis l'hote), workspace : $WORKSPACE_DIR"

# sshd devient le processus principal (voir le CMD du Dockerfile). Deux
# consequences qui valent d'etre dites :
#
#   - ses journaux d'authentification arrivent dans "docker logs codelab-dev",
#     y compris les refus. Un "Permission denied (publickey)" cote client ne
#     dit jamais pourquoi ; c'est ici qu'on le lit.
#   - il recoit le SIGTERM de "docker stop" et s'arrete proprement. La version
#     precedente lancait sshd en tache de fond derriere un veilleur Python qui,
#     en PID 1 et sans gestionnaire de signal, ignorait SIGTERM : chaque arret
#     attendait les dix secondes du delai de grace avant un SIGKILL.
exec "$@"
