FROM python:3.13-slim

ENV DEBIAN_FRONTEND=noninteractive
ENV PYTHONUNBUFFERED=1
ENV PYTHONDONTWRITEBYTECODE=1

WORKDIR /opt/codelab/dev

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        openssh-server \
        git \
        curl \
        ca-certificates \
        sudo \
        acl \
        postgresql-client \
        redis-tools \
    && rm -rf /var/lib/apt/lists/*

# NODE 24, ET PAS CELUI DE DEBIAN.
#
# Codex s'installe par npm, et le nodejs empaquete par Debian est plusieurs
# versions en arriere. NodeSource est la facon documentee d'avoir une version
# recente, et il fournit npm avec.
#
# Version de la BRANCHE epinglee (24.x) et non "current" : une branche LTS
# recoit des correctifs, pas des changements de comportement.
# gnupg ne sert qu'au depot NodeSource, le temps de verifier sa signature :
# il est installe et retire DANS LA MEME COUCHE, sans quoi il resterait dans
# l'image -- une couche Docker ne rend jamais ce qu'une couche suivante
# supprime.
RUN apt-get update \
    && apt-get install -y --no-install-recommends gnupg \
    && curl -fsSL https://deb.nodesource.com/setup_24.x | bash - \
    && apt-get install -y --no-install-recommends nodejs \
    && apt-get purge -y gnupg \
    && apt-get autoremove -y \
    && rm -rf /var/lib/apt/lists/* \
    && node --version && npm --version

# Groupe partage entre les trois services qui ecrivent dans /workspace
# (dev, dagster, app-manager). GID FIXE et identique dans les trois images :
# le noyau ne connait que des numeros, un groupe de meme nom mais de gid
# different dans deux conteneurs ne donne aucun droit commun sur le bind
# mount. Ne jamais changer ce numero sans reappliquer les permissions sur un
# workspace existant (supprimer /workspace/.codelab/permissions-v* suffit).
#
# « codelab » est le SEUL groupe secondaire de vscode, et ce n'est pas un
# oubli. Ce conteneur porte un agent de developpement qui execute des
# commandes sans qu'on relise chacune : l'ajouter a sudo, wheel ou docker lui
# donnerait credentials.env -- mot de passe d'administration du panneau, cle
# privee SSO, mot de passe SMTP -- et, par la, la stack entiere. Un test
# retient cette ligne (checks.py, section 36).
RUN groupadd -g 2000 codelab \
    && useradd -m -u 1000 -s /bin/bash vscode \
    && usermod -aG codelab vscode \
    && chown -R vscode:vscode /home/vscode

# umask par defaut des sessions SSH. Pose ici et pas seulement dans un
# profil shell : sshd applique cette valeur a TOUTES les sessions, y compris
# celles qui ne lisent ni /etc/profile ni ~/.bashrc -- scp, sftp, et le
# serveur distant que VS Code Remote-SSH installe et lance lui-meme.
RUN sed -i 's/^UMASK.*/UMASK\t\t002/' /etc/login.defs \
    && grep -q '^UMASK' /etc/login.defs || echo 'UMASK 002' >> /etc/login.defs

# dagster et dagster-webserver servent a lancer un job a la main en SSH
# ("dagster asset materialize"), sans passer par l'interface. psycopg donne
# un client Postgres utilisable directement depuis un script du workspace.
RUN pip install --no-cache-dir \
    dagster \
    dagster-webserver \
    "psycopg[binary]"

# Codex, l'agent de developpement en ligne de commande d'OpenAI, utilisable
# depuis une session SSH. Installe globalement (/usr/local/bin/codex), donc
# dans le PATH de l'utilisateur "vscode" comme de root.
#
# npm resout ici la dependance optionnelle correspondant a l'architecture de
# build (@openai/codex-linux-x64 ou -linux-arm64) -- les deux images sont
# publiees, les deux fonctionnent. node et npm viennent de NodeSource, plus
# haut : la base python:3.13-slim n'en a pas.
#
# Volontairement non epingle, comme les paquets pip ci-dessus : la version
# est celle du jour du build. Pour figer, remplacer par "@openai/codex@X.Y.Z".
RUN npm install -g @openai/codex \
    && npm cache clean --force

# LA VIDEO DE PRESENTATION D'UN PROJET (« codelab video »), sans IA ni
# service en ligne : Chromium (par Playwright) filme l'application, Piper
# synthetise la voix off en francais sur le processeur, habillage.mjs dessine
# le titre, la fenetre et la musique, ffmpeg monte le tout.
# Le scenario est du code du projet (video/scenario.mjs) ; le hub montre
# ensuite video/presentation.mp4 sur la tuile de l'application.
#
# LES OUTILS LOURDS S'INSTALLENT AU PREMIER TOURNAGE, pas ici. Vecu : « no
# space left on device », puis une image du poste de 2,93 Go dont la video
# prenait pres de la moitie, pour une commande que tout le monde ne lance
# pas. « codelab video » installe la premiere fois, sous le compte des
# sessions et dans /opt/codelab/outils-video (un volume, voir le compose) :
# la coquille de Chromium, ffmpeg, Piper et sa voix. Voir « les outils de la
# video » dans dev/codelab.
#
# Restent dans l'image ce qui demande root :
#   - les bibliotheques de Chromium : la liste « chromium » de Playwright
#     pour Debian 13 (nativeDeps.js de la version epinglee), et les polices
#     latines et emoji. Sans xvfb ni les polices chinoises, japonaises et
#     thaies de « --with-deps » : la coquille sans ecran n'a pas d'ecran a
#     simuler, et les applications du poste sont en francais ;
#   - Playwright lui-meme (13 Mo), que fabriquer.mjs importe.
# LA LISTE SE VERIFIE ICI : la coquille de la version epinglee est
# telechargee dans un dossier jetable, ldd dit s'il lui manque une
# bibliotheque, et le build echoue plutot que le premier tournage. Le
# dossier part dans la meme couche : rien n'en reste dans l'image.
#
# ESSAYE ET ECARTE :
#   - « playwright install --with-deps chromium » : il installe aussi le
#     Chromium complet (372 Mo mesures) que le tournage, sans ecran, ne lance
#     jamais, et xvfb et les polices d'Asie (pres de 100 Mo) ;
#   - installer au premier tournage avec apt : le compte des sessions n'a
#     pas root, et ne l'aura pas (voir le groupe codelab plus haut). D'ou un
#     ffmpeg statique (imageio-ffmpeg, par pip) plutot que celui de Debian ;
#   - le ffmpeg de Debian dans l'image : pres de 200 Mo de bibliotheques
#     (estimation sur les index Ubuntu 24.04), pour la seule video.
# Des couches a part, AVANT la copie des scripts : modifier fabriquer.mjs ne
# retelecharge rien.
ARG PLAYWRIGHT_VERSION=1.56.1
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        libasound2t64 libatk-bridge2.0-0t64 libatk1.0-0t64 libatspi2.0-0t64 libcairo2 \
        libcups2t64 libdbus-1-3 libdrm2 libgbm1 libglib2.0-0t64 libnspr4 libnss3 \
        libpango-1.0-0 libx11-6 libxcb1 libxcomposite1 libxdamage1 libxext6 libxfixes3 \
        libxkbcommon0 libxrandr2 \
        libfontconfig1 libfreetype6 fonts-liberation fonts-noto-color-emoji \
    && rm -rf /var/lib/apt/lists/* \
    && mkdir -p /usr/local/share/codelab/video \
    && cd /usr/local/share/codelab/video \
    && npm install --no-audit --no-fund --omit=dev "playwright@${PLAYWRIGHT_VERSION}" \
    && npm cache clean --force \
    && essai="$(mktemp -d)" \
    && PLAYWRIGHT_BROWSERS_PATH="$essai" node node_modules/playwright/cli.js install --only-shell chromium \
    && coquille="$(find "$essai" -type f -name headless_shell | head -n 1)" \
    && [ -n "$coquille" ] \
    && ! ldd "$coquille" | grep "not found" \
    && rm -rf "$essai" \
    && mkdir -p /opt/codelab/outils-video \
    && chown vscode:vscode /opt/codelab/outils-video
# L'habillage (habillage.mjs : titre anime, fenetre, sous-titres, musique
# composee sur place) ecrit ses titres en Manrope, la police du panneau,
# copiee a cote : aucune police chargee en ligne pendant le montage.
COPY dev/fabriquer.mjs dev/scenario-modele.mjs dev/habillage.mjs /usr/local/share/codelab/video/
COPY app-manager/app/manrope-latin.woff2 app-manager/app/LICENCE-manrope.txt /usr/local/share/codelab/video/

COPY dev/entrypoint.sh /opt/codelab/dev/entrypoint.sh
RUN chmod +x /opt/codelab/dev/entrypoint.sh

# Manuel CodeLab lu par les agents (Codex et compagnie) : regles de perimetre,
# acces a la base, conventions Dagster et app-manager. Depose dans l'image
# plutot que dans /workspace : c'est de la documentation de l'ENVIRONNEMENT,
# elle doit suivre la version des images, pas rester figee dans le volume.
# L'entrypoint le recopie en AGENTS.md global au demarrage, et
# "codelab create" et "codelab update" l'installent dans un projet.
COPY dev/AGENTS.md /usr/local/share/codelab/AGENTS.md
# « Se connecter avec CodeLab » : les modules que « codelab create » depose
# dans chaque projet (Python et Node, sans dependance).
COPY dev/codelab_auth.py dev/codelab_web.py dev/codelab-auth.js dev/codelab-web.js \
     /usr/local/share/codelab/modeles/

# Outil de projet : "codelab create" (un projet complet), "codelab update"
# (le remettre au niveau de la stack), "codelab video" et "codelab help".
# Dans le PATH de toutes les sessions SSH, d'ou /usr/local/bin. Sans
# extension : c'est un executable, pas un fichier a sourcer.
# Une base, un compte : le script partage avec codelab-postgres et le
# panneau, et le crochet qui donne a chaque shell le compte du projet ou il
# se trouve (voir dev/entrypoint.sh, « le gardien des bases »).
COPY postgres/proteger-base.sql /usr/local/share/codelab/proteger-base.sql
COPY dev/bases-du-dossier.sh /usr/local/share/codelab/bases-du-dossier.sh
COPY dev/codelab /usr/local/bin/codelab
RUN chmod +x /usr/local/bin/codelab

RUN mkdir -p /run/sshd \
    && sed -i 's/#PubkeyAuthentication yes/PubkeyAuthentication yes/' /etc/ssh/sshd_config \
    && sed -i 's/#PasswordAuthentication yes/PasswordAuthentication no/' /etc/ssh/sshd_config \
    && sed -i 's/#PermitRootLogin prohibit-password/PermitRootLogin no/' /etc/ssh/sshd_config

EXPOSE 22

# Toute la logique de demarrage (permissions, cles SSH, identifiants
# Postgres) vit dans dev/entrypoint.sh : un script versionne et testable,
# plutot qu'une ligne de shell echappee dans un CMD.
#
# sshd EST le processus principal du conteneur -- il n'y a pas de veilleur
# separe a garder en vie a cote. "-D" le maintient au premier plan et "-e"
# envoie ses journaux sur stderr, donc dans "docker logs".
ENTRYPOINT ["/opt/codelab/dev/entrypoint.sh"]
CMD ["/usr/sbin/sshd", "-D", "-e"]
