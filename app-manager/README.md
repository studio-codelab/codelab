# codelab-app-manager — le panneau

Le cœur de CodeLab. Un seul service Flask (servi par waitress) qui :

- **authentifie** tout le monde (comptes, second facteur, clés d'accès) et décide pour Dagster et
  Mailpit ;
- **déclare, construit, lance et supervise** les applications de `/workspace` ;
- **sert les applications** par un reverse proxy, sur une origine à part ;
- **envoie** les mails (par Mailpit), les alertes et les invitations ;
- **sauvegarde** son propre état et le code de `/workspace`.

| Port | Sert |
|---|---|
| `9001` | le panneau et son API |
| `9002` | toutes les applications, sous `/<nom>/` (`APP_MANAGER_APPS_PORT`, `0` pour les remettre sur `9001` ; s'il ne s'ouvre pas, même repli) |
| `9101`–`9140` | le port interne de chaque application (`$PORT`), non publié : le `9002` le relaie |

Ce que l'utilisateur voit du panneau est décrit dans [`FONCTIONNALITES.md`](../FONCTIONNALITES.md) ;
ses garanties de sécurité dans [`SECURITE.md`](../SECURITE.md).

## Fichiers

| Fichier | Rôle |
|---|---|
| `Dockerfile` | Python 3.13, Node 24 et npm (binaires officiels, la même branche que `codelab-dev`), `tailscale` et `tailscaled` (binaires officiels, pour l'accès depuis internet), git ; Flask, waitress, psutil, qrcode, webauthn, psycopg, cryptography |
| `entrypoint.sh` | permissions partagées sur `/workspace`, puis démarrage |
| `app/app.py` | le service en un fichier : imports et constantes partagés, puis quinze parties (authentification, API, cycle de vie, proxy, mails, sauvegardes, Tailscale Funnel, serveur HTTP), puis `main` |
| `app/stockage.py` | la base SQLite : connexions, schéma versionné (`MIGRATIONS`), sauvegarde cohérente |
| `app/dashboard.html`, `app/login.html`, `app/suppression.html` | les pages du panneau (la dernière : celle d'un compte en attente de suppression) |
| `app/panneau.js` | le script de `dashboard.html`, en neuf parties (`00-socle` à `08-reglages`), servi à une session par `/panneau.js?v=<empreinte>` et gardé en cache jusqu'au déploiement suivant |
| `app/theme.css` | **toutes** les couleurs, formes et tailles, pour les deux styles et leurs thèmes clair et sombre, et les teintes du nuancier ; servi aussi aux applications |
| `app/ouvrir.html` | le cadre d'une application ouverte depuis le hub installé (`/ouvrir.html`) : bords de l'écran, barre d'état et barre de geste, geste retour ; page à marqueurs remplie par `ouvrir_dans_le_panneau` |
| `app/environnement-app.js` | injecté par le proxy en tête de chaque page d'application : mode, appareil, plateforme, bords ; simule iOS dans le cadre |
| `app/mode.js` | le **mode** : site web ou application (icône de l'écran d'accueil), lu une fois et posé sur `<html>` (`mode-app` / `mode-site`) pour ses pages ; la **largeur** (téléphone, tablette, ordinateur) se règle en CSS, avec les seuils décrits en tête de `theme.css` |
| `app/*.woff2`, `app/LICENCE-*.txt` | Manrope, auto-hébergée, servie par liste blanche (`/polices/<nom>`) ; Plus Jakarta Sans, que seule l'interface Mailpit recopie à sa construction ; leurs licences OFL |

## Cycle de vie d'une application

Le panneau ne crée jamais de projet : il **déclare** un dossier existant de `/workspace`.

1. **Ajout** :
   - le dossier est inspecté et les commandes de build et de lancement sont proposées (Vite, Astro, Parcel,
     CRA, Angular, Next.js, Django, Flask, `Procfile`, page statique) ;
   - un port libre est attribué dans `9101`–`9140`.
2. **Nom et adresse.** Le nom saisi est libre. L'adresse en est dérivée : minuscules, espaces et
   caractères interdits changés en tirets (`Mon Site` → `/mon-site/`).
   - Une adresse vide est refusée, de même qu'une adresse prise par une route du panneau
     (`adresses_reservees()`).
   - Renommer met à jour l'adresse, les droits et les fichiers.
3. **Lancement** : `bash -lc <commande>` dans le dossier.
   - **Identité** : un uid propre, dérivé du nom (`APP_MANAGER_UID_BASE`, 10000 par défaut), groupe
     `codelab`, umask `002`.
   - **Isolation** : un namespace utilisateur et de montage où `/workspace` ne contient que le projet,
     et `/tmp` est privé (`APP_MANAGER_ISOLER=0` pour couper).
   - **Mémoire** : une limite optionnelle (`RLIMIT_AS`).
   - **Journal** : la sortie va dans `logs/<nom>.log`, avec rotation à 2 Mo.
4. **Environnement** :
   - `PORT`, `CODELAB_APP`, `PYTHONUNBUFFERED`, un `HOME` dédié ;
   - `CODELAB_SSO_PUBLIC_KEY`, `CODELAB_SSO_ISSUER`, `CODELAB_SSO_AUDIENCE` ;
   - les blocs `codelab-postgres`, `codelab-redis` et `codelab-mailpit` de `credentials.env`, relus à
     chaque lancement ;
   - **jamais** : `APP_MANAGER_*`, le bloc `codelab-alertes`, la clé privée SSO, ni `PATH`, `HOME`,
     `PYTHONPATH`, `PYTHONHOME`, `LD_PRELOAD` ou `LD_LIBRARY_PATH` lus dans le fichier.
5. **Build** : même identité et même environnement, délai de 10 minutes, sortie dans le journal.
6. **Surveillance** (`monitor_tick`, toutes les 10 s) :
   - un crash est relancé, 5 fois au plus en 10 minutes ; au-delà, « boucle de crash » et alerte ;
   - une sonde TCP sur le port interne donne l'état « Ne répond pas » ;
   - les applications par défaut sont remises en route ;
   - les mises à jour automatiques : une application qui a la case, dont un commit plus récent que
     sa version en service attend depuis deux minutes (`DELAI_MAJ_AUTO`), est construite puis
     redémarrée (`maj_auto_tick`, en arrière-plan, sous le verrou d'action de l'application) ;
   - le journal d'une application en marche qui dépasse 2 Mo : sa fin passe dans `<nom>.log.1`, puis
     il est vidé sur place (`tourner_le_journal_en_marche`) ; l'application, qui écrit en ajout, n'est
     pas relancée ;
   - une fois par jour (`caches_tick`), les caches de build d'un dossier personnel (`home/<uid>`) qui
     dépassent 256 Mo sont vidés : `.npm/_cacache`, `.npm/_logs`, `.cache/pip`, `.cache/uv`,
     `.cache/yarn`. Jamais pendant un build, jamais `.npm/_npx` ni `.cache/ms-playwright`, et sans
     suivre aucun lien (le dossier appartient à l'application).
7. **Reprise** : au démarrage du panneau, toute application active est relancée.
   **Version en service** : le commit que chaque lancement met en service (celui du dernier build
   s'il y en a un) est noté avec son pid (table `processus`, colonne `commit_`). Un commit plus récent
   dans le dépôt : `/api/apps` le rend dans `mise_a_jour`. Les commits se lisent dans `.git/objects`
   sans lancer `git` (objet isolé seulement : un objet en pack n'a ni message ni compte).
8. **Arrêt** : `SIGTERM` au groupe de processus, puis `SIGKILL` après 3 s.

**Applications par défaut.** `dagster`, `diagnostic` et `mailpit`, réservées à l'administrateur.
- Elles ne se configurent, ne s'arrêtent et ne se suppriment pas (`403` côté serveur).
- Le diagnostic est réinscrit à chaque démarrage : commande `python3 app.py`, build
  `pip install --target vendor "psycopg[binary]"`, visibilité privée.

## Le proxy

- `/<nom>/...` sur `9002` (ou tout chemin de `<nom>.<domaine>`) est relayé vers
  `127.0.0.1:<port interne>/...`, **sans** le préfixe. `:9001/<nom>/` redirige vers cette adresse.
- Réponses quand l'application n'est pas prête :
  - `503` (avec une page) si elle est arrêtée ;
  - `502` si elle démarre encore.
- **En-têtes** :
  - le cookie du panneau et tout en-tête `X-CodeLab-*` envoyé par le navigateur sont retirés ;
  - le proxy ajoute `X-CodeLab-Panneau` (l'adresse du panneau) et, pour une personne connectée,
    `X-CodeLab-Auth` : une assertion EdDSA/JWT valable 60 s, avec `aud` = l'application.
  - S'y ajoutent, à titre indicatif seulement, `X-CodeLab-User`, `X-CodeLab-Role`, `X-CodeLab-Email`
    et `X-CodeLab-Authenticated`.
- **Visibilité** : une application privée exige une session autorisée pour elle. Sans session, la
  personne passe par `/login?suite=/ouvrir.app/<nom>/<chemin>` . Une application ne peut devenir
  publique que si Tailscale Funnel est allumé (son adresse est l'adresse publique). `locale` (« Réseau local ») : publique pour
  une requête du réseau local (`client_est_local`), privée sinon, Funnel compris
  (`ouverte_sans_compte`).
- **Connexions** : le proxy garde ses connexions vers chaque application (au plus une par fil, 4 s
  d'inactivité). `GET` et `HEAD` se rejouent une fois si l'application avait fermé la connexion ;
  les autres méthodes partent toujours sur une connexion neuve et ne sont jamais rejouées.
- **Redirections** : celles qui restent dans l'application sont suivies par le proxy (règles
  d'urllib) ; celles vers une autre adresse repartent au navigateur.
- **Cadre** : `frame-ancestors` est ajouté si l'application ne le pose pas. `nosniff` est toujours
  posé.
- **Limites** :
  - corps de 32 Mo au plus vers une application (`APP_MANAGER_CORPS_MAX_MO`), 2 Mo vers le panneau ;
  - 600 s de silence toléré (`APP_MANAGER_TIMEOUT`).
- **Déconnexion depuis une application** : `/deconnexion.html?app=<nom>&chemin=…` demande confirmation.

## Comptes, mails, alertes

Le fonctionnement des comptes est décrit dans [`SECURITE.md`](../SECURITE.md). Côté service :

**Administrateur**

- Son mot de passe (`APP_MANAGER_ADMIN_PASSWORD`) et son secret TOTP vivent dans `credentials.env`.
- Le nom `admin` est réservé.

**Envoi de mails**

- Tous les mails partent par Mailpit (`APP_MANAGER_MAIL_PAR_MAILPIT`), sauf les mails de sécurité
  (codes, invitations, alerte de connexion admin : `sensible=True`), envoyés en direct sans copie.
- Si Mailpit ne répond pas, le panneau envoie directement par le serveur d'envoi.
- Le panneau publie ce serveur à Mailpit dans le bloc `codelab-relais-mail`.

**Deux configurations d'envoi**

- **D'origine** : le bloc `codelab-alertes` de `credentials.env`, aussi lu par le capteur Dagster.
  Le panneau ne le réécrit jamais.
- **Personnalisée** : saisie dans *Paramètres > E-mail*, chiffrée en base. Elle est essayée avant
  d'être enregistrée. Si un envoi échoue, le mail repart par celle d'origine. Vider l'hôte revient à
  celle d'origine.

| Clé (`codelab-alertes`) | Rôle |
|---|---|
| `SMTP_HOST`, `SMTP_PORT` | serveur d'envoi (587 STARTTLS, 465 SSL) |
| `SMTP_TLS` | `starttls` (défaut), `ssl`, `none` |
| `SMTP_USER`, `SMTP_PASSWORD` | optionnels ; Gmail exige un mot de passe d'application |
| `ALERTE_FROM` | expéditeur, si différent de `SMTP_USER` |
| `ALERTE_ADMIN` | reçoit toutes les alertes |

**Alertes d'application**

- Un mail quand l'application épuise ses 5 relances, puis un autre à son retour. Un arrêt volontaire
  n'en envoie pas.
- Les destinataires se règlent par application ; l'adresse d'alerte de l'administrateur s'ajoute
  toujours.

**Surveillance externe** : une adresse healthchecks.io appelée toutes les 5 minutes, et aussitôt à
l'enregistrement.

## Données : `codelab.db`

Une base SQLite dans `APP_MANAGER_STATE` (`/DATA/AppData/codelab/app-manager` sur l'hôte).

- **Fichier** en `0600`, mode WAL, `secure_delete`.
- **Écritures** : chacune est une transaction.
- **Schéma** versionné par `PRAGMA user_version` : une évolution s'ajoute à `MIGRATIONS` dans
  `stockage.py`.

| Table | Contenu |
|---|---|
| `applications` | dossier, commandes, port, actif, visibilité, catégorie, limite mémoire, titre, description |
| `comptes` | empreinte du mot de passe et sel, adresse vérifiée, suspension, second facteur |
| `acces_applications` | qui ouvre quelle application privée |
| `cles_acces` | clés WebAuthn : clé publique, compteur, nom, dernière utilisation |
| `categories`, `masquees` | catégories du hub ; ce que chaque compte a rangé hors de son hub |
| `journal` | accès, refus, ouvertures, changements de compte (50 000 derniers) |
| `versions_apps`, `apps_vues`, `preferences` | dernière version connue de chaque application (déploiement, build, commit), version vue par chaque compte, disposition du hub (applications et widgets), étapes de suivi déjà vues |
| `appareils` | une ligne par session ouverte (compte, ouverture, dernière activité, adresse, navigateur) ; la retirer déconnecte l'appareil |
| `abonnements_push` | une ligne par appareil abonné aux notifications (compte, session, adresse du service de notification, clés du navigateur) ; supprimée avec la session ou quand le service la dit morte |
| `messages`, `pieces`, `taches`, `sous_taches`, `projets` | les données de Messages d'avant sa séparation : elles passent dans l'application Messages au premier démarrage (`reprendre_la_messagerie`), puis ces tables restent vides. Une migration future les retirera |
| `processus` | processus lancés, retrouvés après un redémarrage du panneau, avec le commit qu'ils ont mis en service (migration 10) |
| `parametres` | réglages en clair : Tailscale Funnel (`tunnel`), conservation du journal… (une ligne `exposition` d'avant le retrait du VPS peut y rester, sans lecteur) |
| `reglages_chiffres` | réglages sensibles, chiffrés (Fernet) avec `APP_MANAGER_CHIFFREMENT_CLE` |
| `meta` | compteurs internes |

- **Pourquoi SQLite** : le panneau doit démarrer et se réparer même si Postgres est en panne.
- **Copie dans Postgres** : le journal et les comptes, sans secret, dans la base `codelab`
  (`APP_MANAGER_PG=0` pour couper).
- **Diagnostic** : il ouvre la base en lecture seule.
- **Très ancienne version** : une installation d'avant `codelab.db` (ses données en fichiers JSON)
  passe d'abord par la version `610e04b`, qui les importe au démarrage. La version actuelle ne lit
  plus ces fichiers.

```sh
sqlite3 /DATA/AppData/codelab/app-manager/codelab.db ".tables"
```

## Tenue en charge

Mesurée sur 4 cœurs, avec waitress et 16 fils, de 1 à 200 clients simultanés, et deux applications
derrière le proxy. Les deux origines étaient séparées.

| Requête | 1 client | 200 clients |
|---|---|---|
| `/health` | 716 req/s, 1 ms | 1 113 req/s, p99 1,7 s |
| `/api/mes-apps` (le hub, toutes les 10 s) | 282 req/s, 3 ms | 112 req/s, p99 2,9 s |
| Proxy, page HTML de 20 Ko (avec injection) | 284 req/s, 3 ms | 323 req/s, p99 3,3 s |
| Proxy, JSON | 365 req/s, 3 ms | 416 req/s, p99 6,4 s |

Le panneau occupe 50 à 100 Mo en mémoire. Ce qui coûte cher, et ce qu'il ne faut pas remettre :

- **un relevé des ports par ligne** (`psutil.net_connections()`) : une liste en fait un seul
  (`_ports_ecoutes`), une tuile de service aucun ;
- **la limite de connexions de waitress** : 100 par défaut, relevée à `APP_MANAGER_CONNEXIONS` ;
- **une compression à chaque requête** : le script du panneau est compressé une fois, au démarrage ;
- **une ressource fixe renvoyée en entier alors qu'elle n'a pas changé** : `theme.css`, `mode.js` et
  les icônes portent une empreinte (`ETag`), et le navigateur reçoit un 304 vide (`revalidable`).

## Sauvegardes

| Archive | Fréquence | Gardées | Réglage |
|---|---|---|---|
| `panneau-<date>.tar.gz` : état du panneau, avec un instantané SQLite cohérent ; ni journaux ni `credentials.env` | `APP_MANAGER_SAUVEGARDE_HEURES` (24) | `APP_MANAGER_SAUVEGARDES_GARDEES` (1, la dernière) | `APP_MANAGER_SAUVEGARDES` (`/sauvegardes`) |
| `workspace-<date>.tar.gz` : code des projets, sans dépendances, builds, caches ni fichiers de plus de 50 Mo | `APP_MANAGER_WORKSPACE_JOURS` (7 jours) | 1, la dernière | — |

Chaque archive est en `0600` et relue avant d'être gardée. Pour restaurer, voir
[`postgres/README.md`](../postgres/README.md#restaurer-létat-du-panneau).

## `credentials.env`

Le fichier unique de secrets, partagé par les services. Chaque service écrit **son** bloc entre
marqueurs (`# ===== <bloc> =====`), sous un verrou `flock`. Le panneau écrit :

- `codelab-app-manager` : `APP_MANAGER_ADMIN_PASSWORD`, `APP_MANAGER_SESSION_SECRET`,
  `APP_MANAGER_CHIFFREMENT_CLE`, `APP_MANAGER_TOTP_SECRET`, `APP_MANAGER_TOURNAGE_CLE` (les
  laissez-passer de `codelab video`, recopiée par `codelab-dev` dans `~/.codelab-tournage`) ;
- `codelab-sso` : la clé de signature des assertions ;
- `codelab-relais-mail` : le serveur d'envoi publié à Mailpit.

Une valeur existante n'est jamais régénérée.

## Variables d'environnement

| Variable | Défaut | Rôle |
|---|---|---|
| `APP_MANAGER_STATE` | `/var/lib/codelab/app-manager` | dossier d'état : `codelab.db`, `logs/`, `home/` des applications |
| `APP_MANAGER_ROOT` | `/workspace` | racine des projets ; tout chemin d'application y est borné |
| `APP_MANAGER_SHARED_CONFIG` | `/var/lib/codelab/config` | dossier de `credentials.env` |
| `MANAGER_PORT` | `9001` | port du panneau |
| `APP_MANAGER_APPS_PORT` | `9002` | port des applications ; `0` = sous le port du panneau |
| `APP_MANAGER_TAILSCALE`, `APP_MANAGER_TAILSCALED` | `/usr/local/bin/tailscale`, `/usr/local/bin/tailscaled` | les binaires de Tailscale Funnel (Paramètres > Sécurité) ; absents, l'interrupteur est grisé |
| `APP_MANAGER_TUNNEL_UID` | `1002` | l'uid de tailscaled et de tailscale, qu'aucune application ne partage |
| `APP_MANAGER_HTTPS` | — | `1` force `Secure` sur les cookies de session, d'appareil et de tournage (sinon constaté à chaque requête) |
| `APP_MANAGER_ADMIN_2FA` | `1` | `0` : marche arrière si le second facteur admin est perdu |
| `APP_MANAGER_ISOLER` | `1` | isolation du système de fichiers par application |
| `APP_MANAGER_UID_BASE`, `APP_MANAGER_UID_PLAGE` | `10000`, `5000` | plage des uid par application |
| `APP_MANAGER_RUN_AS_UID`, `APP_MANAGER_RUN_AS_GID` | `1001`, `2000` | identité de repli et groupe partagé |
| `APP_MANAGER_THREADS` | `16` | threads de waitress ; les flux de journal en prennent la moitié au plus |
| `APP_MANAGER_TIMEOUT` | `600` | silence toléré sur une connexion, en secondes |
| `APP_MANAGER_CONNEXIONS` | `1000` | connexions ouvertes en même temps, inactives comprises (waitress en accepte 100 par défaut, et au-delà les suivantes attendaient jusqu'à 12 s) |
| `APP_MANAGER_CORPS_MAX_MO` | `32` | taille maximale d'une requête vers une application |
| `APP_MANAGER_PG`, `APP_MANAGER_PG_BASE` | `1`, `codelab` | copie du journal et des comptes dans Postgres |
| `APP_MANAGER_MAIL_PAR_MAILPIT` | `1` | envoi des mails du panneau par Mailpit |
| `APP_MANAGER_MAILPIT_SMTP_HOTE`, `APP_MANAGER_MAILPIT_SMTP_PORT` | `codelab-mailpit`, `1025` | SMTP de Mailpit |
| `APP_MANAGER_DAGSTER_*`, `APP_MANAGER_MAILPIT_*` (`_HOTE`, `_PORT`, `_AMONT`) | proxy et services de la stack | où sonder Dagster et Mailpit |
| `APP_MANAGER_SAUVEGARDES`, `APP_MANAGER_SAUVEGARDE_HEURES`, `APP_MANAGER_SAUVEGARDES_GARDEES`, `APP_MANAGER_WORKSPACE_JOURS` | voir *Sauvegardes* | sauvegardes |
| `CODELAB_VERSION`, `CODELAB_VERSION_DATE` | posés au build | le commit de l'image et sa date (`dev` pour une image construite à la main) |

## Volumes

| Montage | Contenu |
|---|---|
| `/var/lib/codelab/app-manager` | `codelab.db`, `logs/` (dont `tailscale.log`), `tailscale/` (l'état de la machine Tailscale, `0700`), `home/` |
| `/workspace` | les projets |
| `/var/lib/codelab/config` | `credentials.env` (lecture-écriture) |
| `/sauvegardes` | archives du panneau et du code |

## API

Toutes les routes ci-dessous exigent une session, sauf mention contraire, et toute route qui modifie
quelque chose exige le jeton anti-falsification. Les routes marquées **admin** refusent les autres
comptes (`require_admin`).

Toute réponse 5xx du panneau porte un en-tête **`X-CodeLab-Ref`** : six caractères, écrits aussi
dans le journal du conteneur avec la méthode et la route (`docker logs codelab-app-manager | grep
<réf>`). Une exception imprévue y laisse sa pile ; la page ne reçoit que
`{"error": …, "ref": …}`.

| Domaine | Routes |
|---|---|
| Santé | `GET /health` (sans session) ; `GET /api/auth-check` (sans session : 200 si la session est admin, interrogé par le proxy Dagster et Mailpit) |
| Connexion | `GET/POST /login`, `POST /login/second-facteur`, `POST /login/second-facteur/passkey[/options]`, `POST /login/passkey[/options]`, `POST /login/inscription/passkey[/options]`, `POST /login/second-facteur/appareil` (attend l'approbation sur un autre appareil), `POST /logout`, `POST /mot-de-passe/oubli`, `POST /mot-de-passe/reinitialiser` (sans session, sauf `logout`) |
| Invitations | `GET/POST /api/invitations`, `POST /api/invitations/<id>/renvoyer`, `DELETE /api/invitations/<id>` (admin) ; `GET/POST /invitation/<jeton>`, `POST /invitation/<jeton>/passkey[/options]` (créer le compte avec Face ID, sans mot de passe), `GET /api/invitation/<jeton>` (sans session) |
| Tournage | `POST /api/tournage/<app>`, ou `POST /api/tournage` avec `{"dossier": "/workspace/<projet>"}` pour retrouver l'application par son dossier (sans session, réseau local, en-tête `X-CodeLab-Tournage` : la clé de tournage) rend un ticket à usage unique d'une minute, avec le nom affiché et la description de l'application (pour les cartons de la vidéo), et démarre l'application si elle est arrêtée ; `GET /<app>/?codelab-tournage=<ticket>` l'échange contre le cookie `codelab-tournage` (dix minutes, cette application seule). Voir la règle 12 ter de `SECURITE.md` |
| Notifications | `GET /api/notifications` (clé publique VAPID, cet appareil est-il abonné), `POST/DELETE /api/notifications/abonnement`, `POST /api/notifications/essai` |
| Appareils | `GET /api/mon-compte/appareils`, `DELETE /api/mon-compte/appareils/<id>`, `POST /api/mon-compte/appareils/deconnecter-autres` ; `GET/DELETE /api/utilisateurs/<nom>/appareils` (admin) |
| Mon compte | `GET /api/mon-compte`, `POST/DELETE /api/mon-compte/suppression` (demander, annuler), `PUT /api/mon-compte/profil` (prénom, nom), `POST /api/mon-compte/email[/code\|/confirmer]`, `POST /api/compte/mot-de-passe`, `GET/POST/DELETE /api/mon-compte/passkeys[/options\|/<id>]`, `GET /api/passkeys/etat` (sans session), `GET /qr/totp.svg`, `GET /approuver/<id>` et `POST /api/approbations/<id>` (`{nombre}` ou `{refuser}` : répondre, depuis un appareil connecté, à une connexion en attente), `GET /api/mon-compte/totp`, `POST /api/mon-compte/totp/preparer\|activer\|retirer` (application d'authentification d'un compte) |
| Version (admin) | `GET /api/version` : le commit de l'image et sa date (aucun appel sortant) |
| Sécurité | `GET /api/securite`, `POST /api/securite/totp/preparer\|activer\|desactiver` ; `GET /api/sauvegardes` (dernières archives, alerte hors serveur), `GET /api/sauvegardes/<nom>` (télécharge, note la copie), `PUT /api/sauvegardes/copie` (`{externe}`), `GET/PUT /api/journal/conservation` (`{mois}` : 3, 6, 12, 24 ou 0), `GET/PUT /api/tunnel` (`{actif, cle, nom, deconnecter}`, chaque champ facultatif ; rend l'état, les deux adresses, et seulement *si* une clé est enregistrée), `GET /api/tunnel/qr` — admin |
| Comptes (admin) | `GET/POST /api/utilisateurs`, `PUT/DELETE /api/utilisateurs/<nom>`, `GET/PUT /api/apps/<nom>/acces`, `GET /api/activite`, `GET /api/activite/carte` |
| Applications (admin) | `GET /api/apps`, `GET /api/browse`, `GET /api/detect`, `POST /api/add`, `PUT/DELETE /api/app/<nom>`, `POST /api/app/<nom>/renommer`, `POST /api/app/<nom>/archiver\|desarchiver` (`GET /api/apps` les rend dans `archivees`), `POST /api/toggle\|restart\|build\|deploy\|visibility/<nom>`, `POST /api/apps/<nom>/mettre-a-jour` (build puis redémarrage ; `409` si l'un échoue, l'application garde sa version), `PUT /api/apps/<nom>/maj-auto` (`{actif}`), `GET /api/metrics/<nom>`, `GET /api/logs/<nom>[/stream]`, `PUT/DELETE /api/app/<nom>/logo` |
| Hub | `GET /api/mes-apps` (avec `nouvelle_version`, `ouverte_le` et `presentation` par application ; pour un compte utilisateur, `services` porte sa tuile Messages, dont `lien` mène à `/messages`), `POST/DELETE /api/mes-apps/<nom>/masquer`, `POST /api/mes-apps/<nom>/ouverte` (note la version vue), `GET/PUT /api/hub/disposition` (la composition du hub et le catalogue des widgets permis), `GET /api/hub/pouls?quoi=serveur,activite` (admin : la charge de la machine, mesurée toutes les dix secondes par le moniteur, et les ouvertures des quatorze derniers jours, pour les widgets Serveur et Activité), `GET /api/icon/<nom>`, `GET /api/presentations/<nom>/video\|affiche` (la vidéo du projet, avec les droits de l'application, requêtes `Range` acceptées), `GET /api/categories` (tous) ; `PUT /api/apps/<nom>/presentation` (admin : `{visible}`, la montrer dans le hub ou non), `PUT /api/categories` (admin) |
| Messages (relais vers l'application) | `POST /api/messages` (`pieces` : les identifiants déposés), `POST /api/pieces` (le corps est le fichier, son nom dans `X-Nom-Fichier`), `GET /api/pieces/<id>` (l'auteur, ou l'administrateur), `GET /api/mes-messages` (ses messages et leur avancement), `POST /api/mes-messages/vus` (tous) ; `GET /api/messages/nouveaux?apres=<ts>` (admin : ce qui est arrivé, pour l'annoncer). Le reste (boîte, tâches, projets, export) est l'API de l'application Messages : voir [`workspace/messages/README.md`](../workspace/messages/README.md). Elle ne répond pas : 503 |
| Alertes (admin) | `GET/POST /api/alertes`, `PUT /api/alertes/application/<nom>`, `GET/POST /api/surveillance-externe` |
| Pages | `/`, `/apercu`, `/applications[/<nom>[/<onglet>]]`, `/utilisateurs`, `/messages` (la rubrique d'un compte, ouverte depuis sa tuile du hub ; l'administrateur part dans l'application), `/parametres[/<onglet>]`, `/ouvrir.app/<nom>/<chemin>`, `/deconnexion.html` ; `/espace` redirige vers `/` |
| Ressources | `/theme.css`, `/couleur.css?c=<6 chiffres hexadécimaux>` (la couleur personnalisée), `/mode.js`, `/icone-192.png`, `/icone-512.png`, `/icone-512-maskable.png`, `/polices/<nom>`, `/favicon.*`, `/apple-touch-icon*.png`, `/manifest.webmanifest` (sans session) ; `POST /api/erreur-navigateur` |
| Proxy | `/<nom>/...` sur le port des applications |

## Développer, tester

```bash
python3 -m pytest workspace/diagnostic/tests -q     # depuis la racine du dépôt

docker build -f app-manager/Dockerfile -t codelab-app-manager-test .
docker run --rm -p 9001:9001 -p 9002:9002 \
  -v "$PWD/workspace-test:/workspace" \
  -v codelab-app-manager-test-state:/var/lib/codelab/app-manager \
  codelab-app-manager-test
```

Au premier lancement, le mot de passe administrateur apparaît dans `docker logs`.

**Style et réglages** : un seul style (`data-style="design" data-variante="bento"`). Le cookie
`codelab-hub` (valeurs séparées par des points, ex. `icones.vertical.prune`) est lu par le serveur
(`REGLAGES_HUB`), qui pose `data-tuiles`, `data-defilement`, `data-widgets` et `data-couleurs` sur
`<html>` avant le premier affichage ; rien d'inconnu n'est recopié. Un écran en portrait (tablette
debout) défile toujours vers le bas : la page pose alors la classe `hub-vertical`.

**Conventions de l'interface** :
- jamais d'`alert()`, `confirm()` ni `prompt()` : une confirmation dont le bouton porte le verbe, et
  des notifications pour les erreurs ;
- l'accent de couleur ne désigne que ce qui se clique ; les états ont leurs propres couleurs ;
- les chiffres s'alignent (`tabular-nums`).
