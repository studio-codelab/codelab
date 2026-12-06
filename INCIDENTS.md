# CodeLab : que faire si…

Une page à lire **avant** d'en avoir besoin. Chaque situation dit quoi regarder, quoi faire, et dans
quel ordre. Les commandes se lancent sur le serveur, dans le dossier où tu as cloné CodeLab (celui
du `docker-compose.yml`). Les données vivent sous `/DATA/AppData/codelab/`.

**Trois règles, quelle que soit la panne :**

1. **Ne supprime rien dans la précipitation.** Renomme (`mv … .avant-incident`) plutôt qu'effacer :
   on revient en arrière en une commande.
2. **Note ce que tu fais, avec l'heure.** C'est ce qui permettra de comprendre, et de faire le bilan.
3. **`credentials.env` est la pièce maîtresse.** Sans lui, les réglages chiffrés sont illisibles. Il
   doit avoir une copie hors du serveur (voir [`SECURITE.md`](SECURITE.md#mise-en-production)).

| Situation | Aller à |
|---|---|
| Le panneau ne s'ouvre plus | [1](#1-le-panneau-ne-souvre-plus) |
| Le serveur entier ne répond plus (alerte de healthchecks.io) | [2](#2-le-serveur-entier-ne-répond-plus) |
| Une application est tombée | [3](#3-une-application-est-tombée) |
| Un compte a été piraté, ou un appareil perdu | [4](#4-un-compte-a-été-piraté-ou-un-appareil-perdu) |
| L'administrateur est bloqué dehors, ou son mot de passe a fuité | [5](#5-ladministrateur-est-bloqué-dehors-ou-son-mot-de-passe-a-fuité) |
| Le disque est plein | [6](#6-le-disque-est-plein) |
| Il faut restaurer | [7](#7-restaurer) |
| L'adresse depuis internet (Tailscale) ne répond plus | [8](#8-ladresse-depuis-internet-tailscale-ne-répond-plus) |
| VS Code ou un agent (Claude Code, Codex) redémarre sans cesse | [9](#9-vs-code-ou-un-agent-redémarre-sans-cesse) |

---

## 1. Le panneau ne s'ouvre plus

Le serveur répond (SSH marche), mais `http://<serveur>:9001/` non.

1. **L'état des conteneurs** : `docker compose ps`. Un service `unhealthy` ou `exited` est le
   suspect.
2. **Le journal du panneau** : `docker logs --tail 200 codelab-app-manager`. Une erreur au démarrage
   (fichier illisible, disque plein, port occupé) s'y lit en clair. Une panne d'une requête porte
   une **référence** courte (« 7F3A2C »), la même que celle affichée dans la page.
3. **Relancer le panneau seul** : `docker compose restart codelab-app-manager`. Les applications
   survivent au redémarrage du panneau, qui les reprend sans les relancer.
4. **Si rien ne change** : `docker compose up -d` remet en place tout ce qui manque.
5. **Toujours rien** : regarde le disque ([6](#6-le-disque-est-plein)), puis restaure l'état du
   panneau ([7](#7-restaurer)).

## 2. Le serveur entier ne répond plus

C'est le cas que la **surveillance externe** (*Paramètres › E-mail et alertes*, healthchecks.io)
signale : le panneau ne l'appelle plus depuis plus de cinq minutes.

1. **Vérifie depuis un autre réseau** (le téléphone en 4G) : une box ou un VPN en panne ressemble à
   un serveur éteint.
2. **Électricité, réseau, machine** : redémarre-la si elle est accessible physiquement.
3. **Au retour**, tout repart seul (`restart: unless-stopped`). Vérifie avec `docker compose ps`,
   puis la tuile **Diagnostic** du hub.
4. **Si la machine ne redémarre pas** (disque mort) : c'est une réinstallation, avec la
   restauration complète ([7](#7-restaurer)). Il te faut alors `credentials.env` et les sauvegardes
   copiés **ailleurs**.

## 3. Une application est tombée

Le panneau la redémarre seul. Une alerte par mail part quand elle ne redémarre plus, puis une autre
à son retour.

1. **Sa fiche** (*Applications › l'application*) : son état, son **journal** (onglet Journal) et
   la cause probable de l'arrêt.
2. **Le fichier du journal**, si la page ne suffit pas :
   `/DATA/AppData/codelab/app-manager/logs/<nom>.log`.
3. **Corriger, puis Mettre à jour** depuis la fiche (build puis redémarrage). Une dépendance cassée
   par la dernière modification se répare souvent en revenant au commit précédent (`git log`,
   `git revert`). Une **mise à jour automatique** qui échoue laisse l'application dans sa version
   d'avant : la carte *Mises à jour* de la fiche et le journal disent pourquoi, et elle n'est pas
   retentée tant qu'aucun nouveau commit n'arrive (décocher puis recocher la case la relance).
4. **Sa base** se restaure seule, sans toucher aux autres ([7](#7-restaurer)).
5. **« Le port … est encore tenu »** : un reste de l'application tient son port. Le panneau termine
   d'office ce qui reste d'une application morte avant de la relancer ; si le message persiste,
   `docker restart codelab-app-manager` libère tous les ports, ou change le port dans la fiche.
6. **Messages ne répond pas** (« Messages ne répond pas pour l'instant » dans le hub) : c'est une
   application comme une autre, sa fiche et son journal (`logs/messages.log`) disent pourquoi. Le
   plus souvent, sa base : « La base de Messages ne répond pas » veut dire Postgres arrêté, ou le
   pilote absent (relance son build). Ses données sont dans la base `messages` ; celles d'avant
   la séparation restent dans `codelab.db` tant qu'elles n'y sont pas toutes arrivées.

## 4. Un compte a été piraté, ou un appareil perdu

**D'abord fermer, ensuite comprendre.**

1. **Suspendre le compte** : *Utilisateurs › le compte › Suspendre*. L'accès se ferme tout de suite,
   sessions ouvertes comprises, et rien n'est effacé : un clic le rouvre.
2. **Déconnecter ses appareils** : dans la même fiche, « Déconnecter partout ». Pour un téléphone
   perdu, cela suffit souvent, sans suspendre.
3. **Lire ce qu'il a fait** : *Utilisateurs › Journal des accès*, filtré sur ce compte. Les
   connexions disent l'adresse IP et le moyen (mot de passe, clé d'accès, code).
4. **Avant de rouvrir** : un nouveau mot de passe, et, si l'appareil qui portait le second facteur
   est perdu, « Réinitialiser le second facteur » dans sa fiche : il en enregistrera un nouveau à
   sa prochaine connexion.
5. **Si un projet a pu être modifié** : `git log` et `git diff` dans `/workspace/<projet>`.

## 5. L'administrateur est bloqué dehors, ou son mot de passe a fuité

Le mot de passe et le secret du second facteur de l'administrateur vivent dans
`/DATA/AppData/codelab/config/credentials.env` (bloc `codelab-app-manager`).

**Mot de passe oublié** : il se relit, il ne se perd pas.

```bash
sudo grep APP_MANAGER_ADMIN_PASSWORD /DATA/AppData/codelab/config/credentials.env
```

**Téléphone perdu (second facteur)** : la marche arrière passe par le compose, pas par le panneau.

1. Dans `docker-compose.yml`, décommente `APP_MANAGER_ADMIN_2FA: "0"`.
2. `docker compose up -d codelab-app-manager`.
3. Connecte-toi au mot de passe seul, enregistre un nouveau second facteur (*Paramètres ›
   Sécurité*).
4. **Recommente la ligne** et relance (`docker compose up -d codelab-app-manager`) : tant qu'elle
   reste active, le second facteur n'est plus exigé.

**Mot de passe fuité, ou doute sur le compte administrateur** :

1. **Change le mot de passe** : remplace la valeur de `APP_MANAGER_ADMIN_PASSWORD` dans
   `credentials.env` (une valeur longue et aléatoire, par exemple `openssl rand -base64 24`).
2. **Ferme toutes les sessions** : remplace aussi `APP_MANAGER_SESSION_SECRET` (`openssl rand -hex
   32`). Chaque appareil devra se reconnecter, comptes utilisateurs compris.
3. `docker compose restart codelab-app-manager`.
4. **Lis le journal des accès** : connexions administrateur, adresses inconnues, réglages modifiés.
5. **Ne touche jamais à `APP_MANAGER_CHIFFREMENT_CLE`** : une autre clé rendrait illisibles tous
   les réglages chiffrés (serveur d'envoi, adresses, clé des notifications).

## 6. Le disque est plein

Les symptômes : des sauvegardes qui échouent, une base qui refuse d'écrire, un panneau qui ne
démarre plus. Le **Diagnostic** surveille l'espace et prévient avant.

1. **Où va la place** :

   ```bash
   df -h /DATA
   sudo du -sh /DATA/AppData/codelab/* | sort -h
   docker system df
   ```

   Pour la taille de chaque base :

   ```bash
   docker exec codelab-postgres psql -U codelab -d dagster -c "SELECT datname, pg_size_pretty(pg_database_size(datname)) FROM pg_database ORDER BY pg_database_size(datname) DESC"
   ```

2. **Ce qui se libère sans risque** :
   - les images Docker de la version d'avant : `docker image prune`, **une fois les conteneurs
     recréés** (`docker compose up -d --force-recreate`). Pas `prune -a` avant : il retirerait aussi
     les images neuves qu'aucun conteneur n'utilise encore, et défairait la mise à jour ;
   - le serveur VS Code : `docker stop codelab-dev`, puis
     `sudo find /DATA/AppData/codelab/vscode-server -mindepth 1 -delete`, puis
     `docker start codelab-dev`. VS Code se réinstalle à la connexion suivante ; réinstalle Claude
     Code et Codex côté serveur (« Install in SSH ») ;
   - les outils de la vidéo : `sudo find /DATA/AppData/codelab/outils-video -mindepth 1 -delete`.
     Le prochain `codelab video` les réinstalle (quelques minutes, environ 700 Mo) ;
   - les caches de build des applications :
     `sudo rm -rf /DATA/AppData/codelab/app-manager/home/*/.npm /DATA/AppData/codelab/app-manager/home/*/.cache` ;
   - une base `codelab_essai_restauration` restée là (un essai interrompu) :
     `docker exec codelab-postgres psql -U codelab -d dagster -c "DROP DATABASE IF EXISTS codelab_essai_restauration"`
     (« is being accessed by other users » : un essai tourne, réessaie dans quelques minutes) ;
   - l'historique de Dagster : dans Dagster, lance le job `menage_de_l_historique` sans attendre
     dimanche ;
   - les dépendances et builds d'un projet (`node_modules`, `.venv`, `dist`), qui se reconstruisent
     au prochain Build ;
   - les vieilles sauvegardes, **une fois copiées ailleurs** : le panneau et Postgres n'en gardent que
     la dernière.

   CodeLab fait la plupart de ce ménage tout seul (voir FONCTIONNALITES.md § 8) : ces commandes
   servent quand le disque est déjà plein.
3. **Ce qu'il ne faut pas effacer** : `config/` (les secrets), `app-manager/codelab.db`, `postgres/`.
   Pour gagner de la place sur la base de données, passe par Postgres, jamais par ses fichiers.
4. **Relance** ce qui s'était arrêté : `docker compose up -d`.

## 7. Restaurer

Les commandes détaillées sont dans [`postgres/README.md`](postgres/README.md#restaurer-une-base).
Les sauvegardes sont dans `/DATA/AppData/codelab/sauvegardes/` :

| Archive | Contient |
|---|---|
| `base-<projet>-<date>.dump` | la base d'un projet (Postgres) |
| `panneau-<date>.tar.gz` | l'état du panneau : comptes, applications, droits, journal, réglages |
| `workspace-<date>.tar.gz` | le code des projets, sans dépendances ni builds |

**Une base seule** : voir [Restaurer une base](postgres/README.md#restaurer-une-base). Restaure
d'abord **à côté** (`diagnostic_restaure`) pour vérifier, puis écrase.

**L'état du panneau** : voir
[Restaurer l'état du panneau](postgres/README.md#restaurer-létat-du-panneau). Le panneau doit être
arrêté, et l'ancien dossier est mis de côté, pas effacé.

**Tout, sur un nouveau serveur** (disque mort, machine perdue) :

1. Installe CodeLab ([`README.md`](README.md#installer)), **sans le démarrer** encore.
2. Remets `credentials.env` dans `/DATA/AppData/codelab/config/`, puis les sauvegardes dans
   `/DATA/AppData/codelab/sauvegardes/`.
3. Le code des projets :

   ```bash
   sudo mkdir -p /DATA/AppData/codelab/workspace
   sudo tar -xzf /DATA/AppData/codelab/sauvegardes/workspace-<date>.tar.gz \
     -C /DATA/AppData/codelab/workspace
   ```

4. L'état du panneau, comme ci-dessus (dans `/DATA/AppData/codelab/app-manager`).
5. `docker compose up -d`, puis restaure chaque base (`pg_restore`, voir plus haut).
6. Reconstruis les projets (**Build** dans chaque fiche : les dépendances ne sont pas dans
   l'archive), puis vérifie avec la tuile **Diagnostic**.

Sans le `credentials.env` d'origine, les réglages chiffrés sont perdus (serveur d'envoi, adresses
d'alerte), les sessions tombent et le mot de passe administrateur change : tout le reste se
retrouve.

---

## 8. L'adresse depuis internet (Tailscale) ne répond plus

L'adresse `https://<machine>.<réseau>.ts.net` est fixe : elle ne change qu'avec le nom de la
machine.

1. **Retrouver l'adresse** : le mail « CodeLab : ton adresse depuis internet », ou Paramètres >
   Sécurité > *Accès depuis internet* depuis le réseau local, ou :
   ```bash
   docker logs codelab-app-manager 2>&1 | grep "tailscale :"
   ```
2. **Lire ce que dit Tailscale** : la carte affiche son dernier refus. Le journal de tailscaled,
   réécrit à chaque lancement :
   ```bash
   docker exec codelab-app-manager tail -n 30 /var/lib/codelab/app-manager/logs/tailscale.log
   ```
   - `HTTPS must be enabled` : active HTTPS dans la console Tailscale (page DNS).
   - `"funnel" node attribute not set` : autorise Funnel dans *Access controls*.
   - « Tailscale attend ton accord » avec un lien : ouvre-le (compte Tailscale connecté), accepte,
     puis éteins et rallume l'interrupteur pour réessayer tout de suite. Sans cela, le panneau
     réessaie seul une fois par minute.
   - Une clé refusée ou expirée : crées-en une autre (Settings > Keys) et colle-la dans la carte.
     Le panneau réessaie une clé refusée une fois par minute.
3. **Repartir de zéro** : *Déconnecter la machine* dans la carte, puis une nouvelle clé. Retire aussi
   l'ancienne machine de la console Tailscale, sinon la nouvelle prend un nom en `-1`.
4. **Couper l'accès tout de suite** : éteindre l'interrupteur. tailscaled s'arrête et l'adresse ne
   répond plus. Elle revient, la même, au rallumage.

## 9. VS Code ou un agent redémarre sans cesse

VS Code se reconnecte, « l'hôte d'extensions s'est arrêté », Claude Code ou Codex s'interrompt. La
cause habituelle : le poste (`codelab-dev`) a atteint son plafond (2,5 Go de mémoire, 4 096
processus) et le noyau a tué un de ses processus. Claude Code pèse à lui seul environ 470 Mo.

1. **Le confirmer.** Dans un terminal du poste (celui de VS Code) :
   ```bash
   codelab memory
   ```
   Il dit le plafond, l'utilisé et le pic, combien de processus ont été tués, quand, et ce qui
   prend la place. Depuis le serveur, le guetteur du poste a écrit chaque manque :
   ```bash
   docker logs codelab-dev 2>&1 | grep "memoire pleine"
   ```
   La sonde « mémoire du poste » du **Diagnostic** le signale aussi. `docker inspect` ne le voit
   pas : `OOMKilled` n'y passe à `true` que si le processus principal (sshd) est tué. Si
   `codelab memory` annonce encore un plafond de 1 280 Mo, le compose n'a pas été réappliqué
   depuis la mise à jour : `docker compose up -d codelab-dev` (sous CasaOS, réimporte
   `docker-compose-casaos.yml`).
2. **Alléger.** Ferme les fenêtres VS Code et les terminaux qui ne servent pas, une seule session
   d'agent à la fois, et désactive sur ce poste les extensions inutiles (Codex si tu n'utilises que
   Claude Code, ou l'inverse). Les réglages qui allègent VS Code sont déjà posés (voir
   [`dev/README.md`](dev/README.md)).
3. **Si la machine a plus de 8 Go**, remonte le plafond de `codelab-dev` sans dépasser le tiers de
   la machine : `mem_limit: 2560m` vaut pour 8 Go (dans `docker-compose-casaos.yml` :
   `deploy.resources.limits.memory`), et l'ensemble des plafonds proportionnellement (voir l'en-tête
   de `docker-compose.yml`). Puis :
   ```bash
   docker compose up -d codelab-dev
   ```
   Les projets, les extensions et la connexion des agents vivent hors du conteneur : rien ne se
   perd.

## Après l'incident

Quelques lignes, à garder avec tes notes :

- **Quoi** : ce qui a cessé de marcher, et pendant combien de temps.
- **Pourquoi** : la cause, pas seulement le symptôme.
- **Comment on l'a vu** : une alerte, un utilisateur, par hasard. Si c'est par hasard, il manque une
  alerte.
- **Ce qui change** : le réglage, la sauvegarde ou la surveillance qui l'aurait évité ou signalé
  plus tôt.
