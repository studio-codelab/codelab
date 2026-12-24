# Rapport d'audit de sécurité — CodeLab

**Cible :** dépôt `studio-codelab/codelab` (panneau app-manager, proxy, tunnel, services, application Messages, diagnostic).
**Déploiement visé :** `https://codelab.appaloosa-adder.ts.net` (Tailscale Funnel).
**Date :** 2026-12-24.
**Méthode :** (1) revue de sécurité **sur code source complet** (≈ 25 000 lignes), confrontée aux invariants de `SECURITE.md` ; (2) **tests dynamiques en boîte noire non destructifs** contre l'instance Funnel live ; (3) **tests de robustesse d'affichage** (panneau lancé localement, rendu Chromium/Playwright sur 4 largeurs × 2 thèmes × rôles admin/utilisateur, avec détection automatique de débordement et d'erreurs console). Recherche de contournements : auth, CSRF, SSRF, XSS, traversée de chemin, injection, open-redirect, cloisonnement des origines, rejeu.

---

## 1. Verdict global

**Aucune vulnérabilité critique ou élevée trouvée.** Le code est d'une maturité de sécurité inhabituelle : contrôle systématiquement côté serveur, défense en profondeur omniprésente (CSP stricte à nonce, séparation d'origines, en-têtes), raisonnement de sécurité documenté à chaque contrôle, et une suite de tests qui fige les invariants. Le dépôt porte les traces d'au moins un audit antérieur (références « audit du 2026-11-11 », « trouvé à l'audit de sécurité ») dont les correctifs sont en place et testés (rejeu de défi WebAuthn, fermeture des sessions au retrait d'une clé).

Les constats ci-dessous sont **de sévérité faible à informationnelle** : des points de défense en profondeur et des dépendances d'hypothèses à documenter/surveiller, pas des portes ouvertes.

| # | Constat | Sévérité | Nature |
|---|---|---|---|
| F1 | La restriction « admin = réseau local » n'est pas revérifiable sur le chemin d'auth de Dagster/Mailpit (nginx masque l'IP cliente) | Faible | Défense en profondeur / dépendance au déploiement |
| F2 | Oracle d'existence des noms d'applications sur l'origine applications (302 vs 404) | Informationnel | Fuite mineure — **non exploitable depuis Internet** sur ce déploiement (origine apps non exposée) |
| F3 | La limite d'essais par IP via Funnel repose sur le comportement supposé de tailscaled vis-à-vis de `X-Forwarded-For` | Informationnel | Hypothèse à vérifier |
| F4 | État de sécurité en mémoire lié au modèle mono-processus (limite d'essais, défis WebAuthn, tickets de tournage) | Informationnel | Contrainte d'architecture à préserver |

---

## 1 bis. Tests dynamiques (instance live + rendu)

### Boîte noire contre l'instance Funnel (`https://codelab.appaloosa-adder.ts.net`)

Tests non destructifs, non authentifiés (quelques requêtes, aucun bruteforce).

| Test | Résultat | Verdict |
|---|---|---|
| En-têtes de sécurité sur `/` et `/login` | CSP stricte à nonce, `HSTS max-age=15552000`, `X-Frame-Options: DENY`, `nosniff`, `Referrer-Policy: no-referrer`, `Permissions-Policy`. `Server: CodeLab` (pas de version) | ✅ conforme au code |
| `/api/apps` avec et sans `X-Forwarded-For: 127.0.0.1` forgé | **401 identique** dans les deux cas | ✅ XFF non cru (règle 12 quater) |
| `/parametres` (admin) non authentifié | 302 → `/login?suite=/parametres` | ✅ |
| `/api/auth-check` (porte Dagster/Mailpit) non authentifié | 401 | ✅ |
| `/zz<script>alert(1)</script>/` sur l'origine panneau | 302 vers `:8443`, charge seulement **URL-encodée** dans un `href` — **aucun `<script>` brut** | ✅ pas de XSS réfléchie sur l'origine panneau |
| Origine applications `:8443` | **connexion réinitialisée** (non joignable depuis Internet) | ℹ️ apps-Funnel non exposé → l'énumération F2 n'est pas atteignable depuis Internet |

**Lecture :** l'edge live se comporte exactement comme le code. L'administration et l'origine des applications ne sont pas exposées publiquement ; seule la connexion l'est, avec tous les en-têtes de durcissement.

### Robustesse d'affichage (rendu Chromium)

Panneau lancé localement (PG/isolation/2FA admin désactivés), 20 rendus sur **téléphone 390×844, tablette 768×1024 et 1024×768, ordinateur 1440×900**, en **thème clair et sombre**, pour la **connexion**, le **hub administrateur** et le **hub utilisateur** (`deviceScaleFactor=2`).

| Contrôle | Résultat |
|---|---|
| **Débordement horizontal** (symptôme n°1 d'un rendu mobile cassé) | **0 px sur les 20 cas** — aucun défilement latéral |
| Erreurs console | une seule, un `503` de fond sur le hub, **artefact du harnais local** (service Messages/PG non lancés), sans effet sur la mise en page |
| Thème sombre | contrasté, lisible, soigné sur toutes les largeurs |
| Connexion mobile/bureau | formulaire centré, clé d'accès + mot de passe, badge « chiffrée côté serveur » — propre |
| **Séparation admin/utilisateur à l'écran** | le hub utilisateur **ne montre aucun widget d'administration** (ni métriques serveur, ni tuiles Dagster/Mailpit) → confirme **visuellement** la règle 12 bis |

Qualité d'affichage jugée **bonne à excellente** sur tous les appareils testés. (Le mode « application » installée — `navigator.standalone` — n'a pas été émulé ici ; il ne change pas la mise en page de fond, surtout la barre d'état et le défilement.)

---

## 2. Détail des constats

### F1 — Dagster / Mailpit : la locality « réseau local » n'est pas appliquée au niveau applicatif (Faible)

**Observation.** `SECURITE.md` (tableau des ports) présente Dagster (`:3000`) et Mailpit (`:8025`) comme protégés par « la session d'administration du panneau, vérifiée à chaque requête ». La passerelle `dagster/proxy/nginx.conf` délègue cette vérification au panneau via `auth_request /_auth` → `GET /api/auth-check`.

`api_auth_check` (`app.py:11369`) exige bien `est_admin()` — un **compte utilisateur ne peut donc pas** atteindre Dagster (bon). **Mais** elle n'appelle pas `refus_admin_hors_reseau()`, contrairement à `require_admin` et au proxy des applications par défaut.

Plus fondamentalement : la requête `/_auth` arrive au panneau **depuis le conteneur nginx** (IP Docker interne, donc « locale »), et le bloc `location = /_auth` ne transmet pas l'IP réelle du visiteur (`X-Original-URI` seulement). Même si `api_auth_check` appelait `refus_admin_hors_reseau()`, le contrôle verrait toujours une IP locale et passerait toujours.

**Conséquence.** La garantie « l'administration de Dagster/Mailpit reste sur le réseau local » ne tient **pas par la logique applicative** ; elle tient uniquement par la non-exposition des ports `3000`/`8025` (contrôle de déploiement, par ailleurs présent dans la checklist de mise en production et dans le fait que Funnel ne mappe que `9011`/`9012`). Un cookie d'administration volé et rejoué **depuis le réseau local ou le tailnet** (qui compte comme « local ») atteindrait Dagster — donc l'exécution de code — là où le même cookie est refusé sur toutes les routes d'administration du panneau.

**Impact réel :** faible. L'exploitation suppose (a) un cookie admin valide volé et (b) un accès réseau à `:3000`/`:8025`, lequel n'est pas exposé par défaut. C'est un écart entre la garantie annoncée (« vérifiée à chaque requête », qui suggère la même frontière que le panneau) et la réalité (locality assurée par le réseau, pas par le code).

**Recommandations.**
- Documenter explicitement dans `SECURITE.md` que la frontière « réseau local » de Dagster/Mailpit est un **contrôle de déploiement** (ports non publiés), pas un contrôle applicatif — pour ne pas suggérer plus que ce que le code applique.
- Optionnel (défense en profondeur) : faire transmettre par nginx l'IP réelle du visiteur à `/_auth` (p. ex. en-tête dédié de confiance, posé par nginx et jamais cru s'il vient du client), et faire appliquer `refus_admin_hors_reseau()` par `api_auth_check` sur cette base. Aligne le comportement sur ce qu'annonce la doc.
- Vérifier au déploiement que `3000`/`8025` sont liés à `localhost`/pare-feu (déjà dans la checklist).

### F2 — Oracle d'existence des noms d'applications (Informationnel)

**Observation.** `proxy_noslash` (`app.py:15400`) renvoie `302` vers `/<n>/` si `n in load()`, sinon `_miss(n)` (404). Pour un **visiteur anonyme**, une application privée existante se distingue donc d'un nom inexistant par le code de réponse (302 → écran de connexion vs 404). `_miss` renomme aussi l'application dans sa page.

**Conséquence.** Énumération des noms de projets déployés (y compris privés) sans authentification — mais **uniquement pour qui peut atteindre l'origine des applications**. Test live : cette origine (`:8443`) n'est **pas joignable depuis Internet** sur ce déploiement (connexion réinitialisée), donc l'oracle n'est pas exploitable à distance ici. Fuite d'information mineure et conditionnée : des **noms**, jamais des données ni l'état d'exécution (règle 12 bis respectée).

**Recommandation.** Facultatif : rendre les réponses uniformes pour un visiteur anonyme (même page/code que l'application existe ou non) tant qu'aucune session n'est présente. À mettre en balance avec l'ergonomie (redirection directe vers la connexion).

### F3 — Limite d'essais via Funnel et `X-Forwarded-For` (Informationnel)

**Observation.** Hors tunnel, `X-Forwarded-For` n'est **jamais** cru — excellent (`_client_ip`, `proxy_non_declare`, règle 12 quater). Via Funnel, `_client_ip` (`app.py:845`) lit le **dernier** élément de `X-Forwarded-For` pour la seule limite d'essais. Le commentaire affirme que « tailscaled REMPLACE `X-Forwarded-For` par l'adresse du visiteur ». Toute la robustesse de la limite par IP sur le chemin Funnel repose sur cette affirmation : si tailscaled **ajoutait** à une valeur fournie par le client au lieu de la remplacer, prendre `[-1]` reste correct ; s'il la laissait passer telle quelle dans certains cas/versions, un attaquant ferait varier l'IP pour contourner la limite par IP.

**Conséquence.** Impact intrinsèquement limité : le second facteur est **obligatoire** pour tous les comptes (le bruteforce du mot de passe seul n'ouvre aucune session), et l'administration est fermée via Funnel. Le risque résiduel se réduit au bruteforce des **codes à 6 chiffres par mail** d'un compte utilisateur, déjà bornés par usage unique + 5 essais + expiration 10 min côté code — donc même limite contournée, la fenêtre reste étroite.

**Vérification partielle en live :** `/api/apps` renvoie une réponse **strictement identique** avec et sans `X-Forwarded-For` forgé → l'en-tête n'influence pas le contrôle d'accès (règle 12 quater confirmée à l'edge). Ce test ne mesure pas directement l'IP retenue pour la **limite d'essais** (non observable sans compte), d'où le maintien du constat.

**Recommandation.** Vérifier empiriquement le comportement de Funnel sur `X-Forwarded-For` pour la version utilisée (observer l'IP vue côté panneau lors d'une connexion). Si le remplacement n'est pas garanti, n'extraire l'IP que lorsque la chaîne XFF a la forme attendue d'une entrée unique posée par tailscaled.

### F4 — État de sécurité en mémoire et modèle mono-processus (Informationnel)

**Observation.** La limite d'essais (`_login_attempts`), les défis WebAuthn (`_defis_emis`), les tickets/sessions de tournage (`_tournage_tickets`, `_tournage_sessions`) et les quotas d'erreurs navigateur vivent dans des dictionnaires de process. Le serveur est **mono-processus, multi-thread** (waitress, `WSGI_THREADS=16`) : l'état est donc partagé et cohérent entre threads — correct aujourd'hui.

Deux points mineurs :
- Les **clés IP** de `_login_attempts` et `_erreurs_navigateur` ne sont jamais purgées (seules les listes de timestamps sont filtrées à la lecture). Croissance mémoire lente sur très longue durée avec beaucoup d'IP distinctes (via Funnel, chaque visiteur garde la sienne). Hygiène, pas faille.
- Toute évolution vers du **multi-processus/multi-worker** (gunicorn, plusieurs `serve()`) casserait silencieusement ces garanties : limite d'essais par worker (plus faible), et surtout défi WebAuthn émis par un worker et vérifié par un autre → `consommer_defi` renverrait `None` (pas un contournement, mais une connexion par clé qui échoue par intermittence), tickets de tournage incohérents.

**Recommandation.** Conserver le modèle mono-processus comme invariant explicite (une ligne dans `AGENTS.md`/`SECURITE.md`). Purger périodiquement les clés IP vides de `_login_attempts`/`_erreurs_navigateur` (balayage dans le moniteur, p. ex.). Si un jour le multi-worker est envisagé, déplacer ces états vers un magasin partagé (Redis, déjà présent).

---

## 3. Ce qui a été testé et tient (invariants vérifiés dans le code)

Points où j'ai cherché une faille et **n'en ai pas trouvé** :

- **Authentification / second facteur.** Pas d'ouverture de session sur mot de passe seul ; TOTP (RFC 6238) et codes à usage unique sous empreinte, 5 essais, expiration ; `secrets.compare_digest` partout ; réponses neutres sur l'existence d'un compte.
- **WebAuthn / clés d'accès (`app.py:8871`+).** Crypto déléguée à la bibliothèque `webauthn` ; `rp_id` et `origin` calculés **côté serveur** ; défi tenu côté serveur, **usage unique**, 5 min (`consommer_defi`) ; `require_user_verification=True` ; propriétaire résolu par **credential id** (jamais par le nom annoncé par le client) ; compteur anti-clonage ; frontière réseau-local appliquée **avant** la cryptographie ; retrait d'une clé → fermeture des autres sessions (règle 7). Repli Ed25519 RFC 8032 correct (`[s]G == R + [h]A`, rejet `s ≥ L`).
- **CSRF (`verifier_jeton`, `app.py:2279`).** `before_request` global sur méthodes mutantes, jeton lié à la session signée, `compare_digest`, exemptions justifiées (connexion/invitation/proxy) et étroites.
- **Séparation des origines + CSP (règle 23).** `script-src` sans `'unsafe-inline'`, nonce par réponse posé sur le gabarit avant toute donnée, `frame-ancestors`, `form-action`, `base-uri 'none'`. BREACH neutralisé (pas de compression sur requêtes à paramètres / non-GET).
- **Proxy des applications (`_proxy`, `app.py:15227`+).** Sélection par **clé exacte** (`n in load()`, pas de traversée) ; `valid_name` réduit à `[a-z0-9_-]` ; retrait du cookie de session/tournage/appareil ; suppression de **tout** en-tête `x-codelab-*` entrant avant injection des vrais ; identité par assertion Ed25519 signée, TTL 60 s, liée à l'`aud` (pas de rejeu inter-applications) ; page d'erreur `_page` échappée (XSS réfléchie corrigée).
- **Cloisonnement.** Règle 19 (aucun secret du panneau aux applications), contrôle d'accès des applications privées **dans le proxy** et non l'interface, applications par défaut réservées à l'administrateur et non attribuables (`peut_voir`).
- **Laissez-passer de tournage (règle 12 ter).** Clé + réseau local + limite d'essais ; ticket usage unique 1 min ; cookie 10 min lié à **une** application non-défaut/non-archivée ; jamais de session panneau.
- **SSRF.** Web Push restreint à une allowlist d'hôtes fournisseurs fixes, HTTPS, port 443, appliquée **à l'abonnement** (pas de rebinding exploitable) ; Funnel reconnu au **port** d'arrivée (non falsifiable), jamais à un en-tête.
- **Open-redirect.** `suite_locale` impose un chemin local (`^/`, pas de `//`, pas de `..`) ; retours d'application via `/ouvrir.app/<n>/` + `chemin_dans_app` (pas de `..`, pas de schéma/hôte).
- **Injection SQL.** Paramètres liés partout ; noms de table en f-string uniquement depuis des **littéraux internes** ; `CREATE DATABASE` via `psycopg.sql.Identifier`.
- **Pièces jointes (Messages).** Type reconnu aux **octets magiques** (PNG/JPEG/GIF/WebP/PDF), reste rejeté ; **SVG refusé** (panneau et Messages) ; PDF servi `application/pdf` + `nosniff` (pas de sniff HTML) ; propriété vérifiée sur `/compte/pieces/<id>`.
- **Messages (règle 18 bis).** Vérifie elle-même le jeton signé à chaque requête ; `/interne/` réservé au rôle `panneau` (qu'aucune session ne porte) ; en-tête `X-Messages` exigé sur les écritures admin/compte ; copie de `codelab_auth.py` conforme.
- **Coffre.** Fernet (AES-128-CBC + HMAC), clé jamais régénérée par-dessus l'existant ; lignes illisibles ignorées, pas détruites.
- **Noms de route (règle 21).** `adresses_reservees` dérivé **de la table des routes live**, pas d'une liste à la main.

---

## 4. Risques résiduels du modèle (déjà documentés dans `SECURITE.md`) — mon avis

Ces points sont **assumés et correctement documentés** par le projet. Je confirme qu'ils sont réels et que leur traitement est raisonnable, avec une nuance.

1. **Origine partagée par toutes les applications** (`:8443` via Funnel). Un script d'une application hostile ouverte par l'administrateur peut agir, dans son navigateur, sur une autre application de la même origine — **y compris Messages** (il peut poser `X-Messages`, `SameSite` ne joue pas en même origine). C'est **le risque le plus substantiel** du déploiement Funnel, car Funnel ne donne pas de sous-domaine par application. La mitigation est opérationnelle : *« n'héberge que des applications dont tu connais le code »*. **Recommandation :** l'énoncer aussi dans l'interface au moment de déclarer/ouvrir une application tierce, pas seulement dans `SECURITE.md`.
2. **`/workspace` partagé par groupe** sans namespaces utilisateur : une application lit les fichiers d'une autre. Assumé.
3. **Dagster garde le super-utilisateur Postgres** : un job peut atteindre toutes les bases. Assumé, Dagster réservé à l'administrateur (voir toutefois F1 sur la frontière réseau).
4. **Sécurité de la boîte mail de chaque utilisateur** : les codes y arrivent. La clé d'accès reste le moyen le plus sûr — bien géré (le mot de passe oublié par mail seul ne prend jamais un compte, règle 4).

---

## 5. Recommandations, par priorité

1. **(F1)** Clarifier dans `SECURITE.md` que la frontière réseau de Dagster/Mailpit est un contrôle de déploiement ; optionnellement faire propager l'IP réelle à `/api/auth-check` et y appliquer `refus_admin_hors_reseau()`.
2. **(F3)** Vérifier le comportement `X-Forwarded-For` de Tailscale Funnel pour la version déployée ; durcir l'extraction si le remplacement n'est pas garanti.
3. **(Modèle §4.1)** Avertir dans l'interface du risque d'origine partagée avant d'ouvrir une application tierce.
4. **(F4)** Figer l'invariant mono-processus ; purger les clés IP mortes ; prévoir Redis si un jour multi-worker.
5. **(F2)** Envisager des réponses uniformes pour les visiteurs anonymes.

---

## 6. Limites de cet audit

- Les **tests live** sont **non authentifiés** (pas d'identifiants) et non destructifs : ils couvrent l'edge (en-têtes, fermeture de l'administration, origines, XSS réfléchie), pas les surfaces post-authentification sur l'instance réelle — celles-ci sont couvertes par la revue de code et le rendu local.
- L'origine des applications (`:8443`) n'étant pas joignable depuis Internet, les tests qui la visaient (séparation d'origine, page `_page`, énumération F2) reposent sur la revue de code, non sur le live.
- Les **rendus** ont été faits sur un panneau local (PG/isolation désactivés) : fidèles pour la mise en page et le responsive, mais un `503` de fond (service Messages absent) apparaît en console — à ne pas confondre avec un défaut de l'instance réelle. Le **mode application installée** (standalone/iOS) n'a pas été émulé.
- Pas d'analyse des **dépendances tierces** (Flask, waitress, cryptography, webauthn, psycopg) au-delà de leur usage ; le projet les épingle et les audite par ailleurs (Dependabot, Trivy, OSV).
- Pas de revue exhaustive ligne à ligne des 16 000 lignes de `app.py` ni du JS client ; priorité donnée aux surfaces à fort impact (authentification, proxy, tunnel, crypto, Messages).
- La robustesse cryptographique de l'implémentation Ed25519 de référence a été vérifiée dans sa structure, pas par vecteurs de test exhaustifs (le chemin par défaut utilise la bibliothèque `cryptography`).
