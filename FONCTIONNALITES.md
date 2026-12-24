# Fonctionnalités de CodeLab

Le catalogue complet de ce que fait CodeLab : chaque fonctionnalité, où elle se trouve et où elle est
détaillée. La sécurité a son propre document : [`SECURITE.md`](SECURITE.md).

## Sommaire

1. [Le panneau](#1-le-panneau)
2. [Applications](#2-applications)
3. [Comptes et accès](#3-comptes-et-accès)
4. [Mails et alertes](#4-mails-et-alertes)
5. [Messages : boîte de réception, projets, planning, feuille de route](#5-messages--boîte-de-réception-projets-planning-feuille-de-route)
6. [Poste de développement](#6-poste-de-développement)
7. [Projets et Dagster](#7-projets-et-dagster)
8. [Données, sauvegardes, restauration](#8-données-sauvegardes-restauration)
9. [Diagnostic](#9-diagnostic)
10. [Exposition sur Internet](#10-exposition-sur-internet)
11. [Installation et mise à jour](#11-installation-et-mise-à-jour)

---

## 1. Le panneau

`http://<serveur>:9001/` — détails : [`app-manager/README.md`](app-manager/README.md).

| Page | Adresse | Pour qui | Ce qu'on y fait |
|---|---|---|---|
| Hub | `/` | tous | les applications ouvrables, une mosaïque à composer, avec ses widgets ; laisser un message à l'administrateur |
| Vue d'ensemble | `/apercu` | admin | compteurs (en ligne, arrêtées, en erreur), charge CPU et mémoire |
| Applications | `/applications`, `/applications/<nom>[/<onglet>]` | admin | liste, puis fiche d'une application |
| Utilisateurs | `/utilisateurs` | admin | comptes, invitations, journal des accès, carte d'activité |
| Messages | `/messages` (redirige vers l'application) ; l'application sur `:9002/messages/`, vues `?vue=planning`, `?vue=feuille`, `?vue=projet&cle=<id>` | admin | application à part, ouverte depuis sa tuile du hub (voir § 5) |
| Messages (compte) | `/messages` | utilisateur | écrire à l'administrateur et suivre ses messages, ouverte depuis la tuile *Messages* de son hub |
| Paramètres | `/parametres/<onglet>` | tous | onglets selon le rôle (voir plus bas) |

- **Une seule application pour tous les rôles.** Le rôle décide de ce que le menu propose. Chaque
  rubrique a son adresse : recharger y ramène, « Précédent » y revient. Un compte utilisateur n'a
  pas de menu : son hub porte ses applications et sa tuile *Messages*, le logo y ramène, et le menu
  du compte ouvre ses paramètres.
- **Deux styles** (*Paramètres > Apparence*), retenus par navigateur. Le reste du panneau
  est le même : menu en pilule, barre du bas sur téléphone, réglages en fenêtre.
  - **Erreurs** : chaque message dit quoi faire ensuite. Une panne du serveur porte une
    **référence** courte (« 7F3A2C »), écrite aussi dans `docker logs codelab-app-manager` ; un
    message d'erreur reste affiché jusqu'à ce qu'on le ferme.
  - **Annuler** : masquer une application ou retirer un widget se rattrape depuis le message de
    confirmation.
  - **Serveur injoignable** : un bandeau le dit, la page garde ce qu'elle affiche, retente toutes les
    5 s et se remet à jour au retour.
  - **Bandeau du haut fondu** : il reste collé en haut, au-dessus des applications ; quand la page
    défile, ce qui passe dessous s'estompe dans le fond de la page, au lieu d'être coupé net. En haut
    de page, rien ne change.
  - **Un seul style, qui se règle** (Paramètres › Apparence) — les anciens « Lanceur » et
    « Bento » n'en diffèrent que par ces réglages, gardés dans un cookie et posés par le serveur avant
    le premier affichage :
    - **Applications** : en *cartes* (nom, état, description) ou en *icônes* seules, comme un écran
      d'accueil (cerclées si l'application ne répond pas ; un widget y prend 2×2, 4×2 ou 4×4 cases).
      **Un téléphone part des icônes**, quatre par ligne, tant qu'on n'a pas choisi soi-même les
      cartes sur ce navigateur ;
    - **Défilement** (grand écran) : *horizontal* (la mosaïque défile de côté, la page jamais vers
      le bas) ou *vertical* (la grille remplit la largeur, la page défile) ; le téléphone défile
      toujours vers le bas ;
    - **Widgets** : *mêlés* aux applications, ou *en haut*, dans leur propre grille. Au téléphone,
      chaque taille a sa forme : *Petit* sur une demi-largeur, *Moyen* en bande basse sur toute la
      largeur, *Grand* deux fois plus haut ; un widget plus rempli grandit au lieu de couper son
      texte. « Dernière ouverte » et « Aperçu » gardent la forme de l'ordinateur : en *Moyen*, une
      bande (l'aperçu à gauche, le nom à droite) ; en *Grand*, une carte haute (l'aperçu en grand,
      le nom dessous) ;
    - **Couleurs** : un nuancier pour la couleur d'accent (Lagon, Océan, Forêt, Prune, Corail,
      Ardoise, Framboise, Ambre, Indigo, Olive), en clair comme en sombre, et **Personnalisée** :
      n'importe quelle teinte, dont le panneau calcule la version claire et la sombre, toujours
      lisibles (texte blanc dessus en clair, 7:1 sur le fond sombre).
    Qui avait choisi le Lanceur retrouve icônes, défilement vertical et widgets en haut.
  - **Un hub vivant** : sous le bonjour (le nom en dégradé d'accent, traversé d'un reflet à
    l'arrivée), la journée en une ligne (« 4 sur 6 en ligne · 2 messages à lire ») ; les tuiles
    montent en cascade à l'ouverture ; les chiffres défilent jusqu'à leur valeur et repartent de
    l'ancienne quand elle change ; jauges, barres et courbes se dessinent à leur première
    apparition seulement (le rechargement toutes les dix secondes ne les rejoue pas) ; à la
    souris, une tuile s'incline à peine vers le pointeur et un reflet le suit. Rien ne bouge quand
    l'appareil demande moins d'animations.
  - **Icônes stables** : le hub se met à jour toutes les dix secondes sans faire clignoter les
    icônes. Une image déjà affichée est gardée telle quelle, même quand la tuile change.
  - **Le menu d'une application** : trois petits points dans le coin de la
    tuile à la souris (au survol de l'icône en mode icônes), un appui long au doigt (le menu
    s'ouvre alors en bas de l'écran), ou le clic droit. Il propose : Ouvrir, Voir la présentation
    (si le projet a une vidéo), Copier le lien, Réglages de l'application (admin) et Masquer du hub.
    Un simple clic ou un simple toucher sur la tuile ouvre toujours l'application.
  - La mosaïque :
    - **Sur un écran large** (défilement horizontal), elle défile de côté et jamais à la verticale : trois rangées à
      la hauteur de la fenêtre, et chaque application ajoute une colonne à droite. La molette fait
      défiler de côté. La recherche est à droite de l'en-tête. On n'ajoute pas d'application depuis
      le hub (c'est l'onglet *Applications*).
    - **Sur téléphone**, elle redevient une colonne qu'on fait défiler vers le bas.
    - **La mosaïque va d'un bord à l'autre** : au repos, la première tuile s'aligne sur le bonjour ;
      en défilant, les tuiles passent jusqu'au bord gauche de la fenêtre. La recherche est tout à
      droite, alignée sur le bouton du compte.
    - **Une amorce de défilement** : quand il reste des tuiles à voir, le bord correspondant les fait
      doucement fondre (il n'y a pas de barre de défilement) ; le fondu disparaît une fois au bout.
    - **Réorganiser le hub** (une icône discrète à droite de la recherche ; *Terminé* ou Échap pour
      sortir) : les tuiles tremblent légèrement ; on en attrape une (au doigt, après un appui de
      0,35 s : elle se soulève, le téléphone vibre ; un doigt qui glisse tout de suite fait défiler
      la page), elle suit le doigt ou la souris, en cartes comme en icônes,
      et les autres glissent pour lui faire place à mesure qu'elle passe ; près d'un bord, la
      mosaïque défile seule. Chaque tuile porte un « − » (retirer un widget, masquer une
      application) ; un widget a ses tailles (petit, moyen, grand) ; au clavier, des flèches
      apparaissent sur la tuile qui a le focus. La disposition (applications et widgets mêlés) est
      gardée côté serveur, **propre à chaque appareil** : ranger le hub du téléphone ne change pas
      celui de l'ordinateur. Un nouvel appareil part de la dernière disposition du compte. Le
      thème, la couleur et la forme des tuiles sont, eux aussi, propres au navigateur. Widgets en haut, chaque tuile reste dans sa
      grille.
    - **Galerie de widgets** (« + » en mode Modifier) : seulement des widgets utiles, propres au hub
      ou à une application du hub, chacun avec ses tailles en aperçu :
      - hub : « Dernière ouverte » (la dernière application ouverte, son icône et la date, sans
        aperçu de la page ; aux couleurs de son icône, et sa vidéo de présentation en boucle, sans le
        son, quand elle en a une ; sinon une lueur qui dérive dans sa couleur et l'icône qui respire), « État des applications » (admin : en ligne, arrêtées, et le compte de ce
        qui est en erreur ou à surveiller), « Messages » à lire (admin), « Sauvegardes » (admin : la
        dernière, sa taille, et l'alerte tant qu'aucune copie n'est sortie du serveur), « Serveur »
        (admin : processeur, mémoire et disque en jauges ; en grand, la courbe des dix dernières
        minutes, la valeur exacte au survol ; « élevé » au-delà de 80 %, « saturé » au-delà de 92 %),
        « Activité » (admin : les ouvertures des quatorze derniers jours en barres, le total, la
        tendance par rapport aux quatorze jours d'avant ; en grand, les applications les plus
        ouvertes), « Nouveautés » (les applications pas encore ouvertes, puis celles mises à jour ;
        dans le hub de départ), « Écrire à l'administrateur » et « Mes messages » (comptes
        utilisateurs). Le
        serveur ne propose et n'accepte que les widgets du rôle : un compte utilisateur ne peut pas
        poser un widget d'administration, même en appelant la route à la main ;
      - applications : « Aperçu » d'une application choisie, en direct, réduit et inerte ; un clic
        l'ouvre.
- **Indicateur « Nouvelle version »** sur la tuile d'une application qui a changé depuis la dernière
  fois que ce compte l'a ouverte : un déploiement ou un build réussi depuis le panneau, ou un
  nouveau commit dans son dépôt git. Une application jamais ouverte n'en porte pas.
- **Indicateur « Nouveau »** (comptes utilisateurs) sur la tuile d'une application à laquelle le
  compte a accès et qu'il n'a encore jamais ouverte depuis le hub ; le résumé du hub les compte
  (« 2 nouvelles »). L'ouvrir l'éteint.
- **Thème clair, sombre ou automatique.** Les jetons de couleur vivent dans
  `app-manager/app/theme.css`, aussi servi aux applications sur `/theme.css`.
- **Installable sur l'écran d'accueil** d'un téléphone ou d'une tablette (manifeste web et icônes fournis),
  et comme application sur ordinateur (Chrome, Edge, Dock du Mac).
  - **« Installer CodeLab »** (*Paramètres › Apparence*, dans le navigateur seulement) : un bouton là où
    le navigateur le propose (Chrome, Edge, Android), sinon le geste à faire (iPhone et iPad :
    Partager › « Sur l'écran d'accueil » ; Mac : Fichier › « Ajouter au Dock »). La carte disparaît
    une fois CodeLab installé.
  - **Icônes** 192 et 512 px, dont une découpable par Android (« maskable ») ; **raccourcis** par appui
    long sur l'icône : Hub, Messages, Paramètres.
  - **Pastille sur l'icône** : les messages à lire (administrateur), les nouvelles d'un message
    envoyé (compte utilisateur), là où l'appareil la connaît.
- **Notifications** (*Paramètres › Apparence*, un interrupteur par appareil), même CodeLab fermé :
  - l'administrateur : un nouveau message, une application qui tombe (et ne redémarre plus), puis son
    retour ;
  - un compte utilisateur : une nouvelle application à laquelle il a désormais accès (une fois par
    accès accordé), et l'avancement d'un message qu'il a envoyé (à l'étude, planifié, en cours,
    fait, non retenu) ;
  - un bouton « Envoyer une notification d'essai » ; toucher une notification ouvre la bonne page ;
  - les mails partent toujours : la notification s'y ajoute ;
  - chiffrées de bout en bout (standard Web Push) : Apple, Google ou Mozilla les transportent sans
    pouvoir les lire. Aucun compte chez eux ;
  - partout en HTTPS : Chrome, Edge, Firefox, Safari sur Mac, et sur iPhone et iPad le panneau
    **installé** sur l'écran d'accueil (iOS 16.4 et plus). Sinon, la carte dit pourquoi ;
  - attachées à l'appareil connecté : le déconnecter depuis *Sécurité* coupe aussi ses notifications.
- **Comportement d'application** une fois ouvert depuis l'icône : pas de zoom (ni pince, ni double
  tape, ni zoom à la saisie), pas de rebond en bout de page, pas de surlignage au toucher ni de
  sélection de texte sur l'interface (les champs et les messages restent copiables), et la barre d'état
  prend la couleur du bandeau, thème clair ou sombre, au lieu d'une bande blanche.
  - **Écran de démarrage** : fond de la couleur du bandeau et logo, au lieu d'un écran blanc ; une
    image par taille d'iPhone et d'iPad (l'iPad debout comme couché), clair et sombre, fabriquée par
    le panneau.
  - **Téléphone : affichage bloqué à la verticale**. Le manifeste demande le portrait au téléphone,
    et Android verrouille l'écran. Il compte à l'installation : après une mise à jour, il faut
    rajouter l'icône à l'écran d'accueil. iOS ne laisse pas une page web se verrouiller : sur
    iPhone, active le verrou d'orientation (Centre de contrôle). La tablette, l'ordinateur et le site
    web tournent librement, tout comme les applications du hub ouvertes dans CodeLab.
  - **Téléphone couché** : si l'iPhone tourne quand même, le panneau reste lisible. Le hub défile vers
    le bas, le bandeau se compacte (56 px), et en mode application le contenu s'écarte de l'encoche.
  - **Barre d'état et barre de geste des applications du hub** : elles prennent la couleur réellement
    affichée en haut et en bas de l'application (comme Safari), et la suivent au défilement : plus de
    bandeau d'une autre couleur au-dessus de la page.
  - **Descriptions des applications de CodeLab** (Dagster, Mailpit, Messages, Diagnostic) : courtes,
    lisibles en entier sur leur tuile.
  - **Tablette** : en portrait, le hub défile vers le bas comme un écran d'accueil ; en paysage, il
    suit le réglage « Défilement ».
  - **Aucune barre de défilement visible**, sur ordinateur, tablette et téléphone, iPhone compris
    (au doigt, c'est un bloc intérieur qui défile : iOS ne laisse pas masquer celle de la page).
  - **Texte lisible au téléphone** : un nom long passe à la ligne (trois lignes sur une tuile, deux
    « À la une ») au lieu de déborder ; les onglets d'une fiche défilent au doigt ; une adresse
    mail se coupe plutôt que de cacher la suite. **Boutons** de hauteur régulière, 44 px au doigt,
    en forme de **capsule** comme dans une application, **texturés** (un grain très fin, un reflet en
    haut, une arête sombre en bas, dans la couleur choisie et dans les deux thèmes), qui **se
    creusent** à l'appui ; les icônes sont **rondes**.
  - **Un appui clique à tous les coups**, au doigt : deux appuis rapides ne font plus zoomer la page
    (le zoom à deux doigts reste permis dans un onglet) ; un bouton s'enfonce sans rétrécir, et un
    appui près de son bord compte ; une petite icône, une puce ou un onglet reçoivent l'appui jusqu'à
    6 px autour de leur dessin ; un élément qui ne révèle quelque chose qu'au survol (le voile
    « Changer » du logo, les trois points d'une icône du hub) ne demande plus deux appuis sur iPhone.
  - **Hors ligne** : l'application s'ouvre quand même, sur « Serveur injoignable », retente toutes les
    5 s et revient d'elle-même. Rien n'est mis en cache que cette page (ni pages du panneau, ni
    données). Il faut une adresse en `https` (ou `localhost`) : c'est une exigence des navigateurs.
  - **Applications ouvertes depuis le hub** : même comportement (pas de zoom, pas de rebond), la barre
    d'état prend la couleur de l'application, et un glissement depuis le bord gauche ramène au hub.
    Le hub **simule iOS** pour elles : elles se croient installées (`navigator.standalone`,
    `display-mode: standalone`) ; comme sur iOS, une page en `viewport-fit=cover` s'étend sous
    l'encoche et reçoit les bords de l'écran (ses `env(safe-area-inset-*)` sont réécrits), les autres
    sont posées dans la zone sûre avec leur couleur autour.
  - **Chaque application est une vraie application** : elle s'installe seule sur l'écran d'accueil
    (manifeste, icône, nom, fournis par le panneau).
  - **L'environnement, posé sur chaque page d'application** : `html.mode-app` ou `mode-site`,
    `data-appareil` (téléphone, tablette, ordinateur), `data-plateforme`, les bords de l'écran en
    variables CSS (`--codelab-bord-haut`…), et `window.CODELAB.environnement` pour le script. Les mêmes
    clés partout : ouverte seule, installée seule ou depuis le hub.
  - **Dans le navigateur**, CodeLab reste un site, adapté au téléphone : zoom permis, applications
    ouvertes directement, pas de page de réserve -- sauf une fois les notifications activées, que
    porte le même service worker.
  - Après la mise à jour, supprimer l'icône puis la rajouter : iOS relit ces réglages à l'ajout.
- **Ce qu'un compte utilisateur ne voit jamais** : l'état des applications (ni pastille, ni cadre
  de couleur, ni compteur ; le serveur ne l'envoie pas) et le détail des erreurs techniques (une
  erreur serveur lui dit seulement de réessayer, avec une référence à donner à l'administrateur).
- **Une application qui ne s'ouvre pas** (arrêtée, muette sur son port, ou dont la page plante) :
  - un compte utilisateur, ou un visiteur d'une application publique, arrive sur « *Nom* est
    momentanément inaccessible », avec « Retour au hub » et « Réessayer », sans un mot sur la cause ;
    l'administrateur est prévenu par mail (une fois par heure et par application, si les alertes sont
    réglées), et la page le dit seulement dans ce cas ;
  - l'administrateur voit la cause (arrêtée, plantée au lancement, ne répond pas encore) et
    « Ouvrir sa fiche ».
- **Connexion refusée** : à partir de trois essais restants, le message dit combien il en reste avant
  la pause de 5 minutes.
- **Chargement** : des lignes grises à la forme du contenu à la place de « Chargement… ».
- **Police auto-hébergée** (Manrope) : aucune requête vers un service tiers.
- **Erreurs JavaScript** de la page envoyées dans les journaux du panneau.

**Onglets des paramètres** : un par catégorie, les mêmes pour tous les comptes (l'administrateur a
en plus *E-mail et alertes* et *Aide*). Sur ordinateur, une colonne à gauche ; au téléphone, une
pastille segmentée d'onglets de même largeur. Au doigt, une carte touchée ne reste pas grisée comme
sélectionnée.

| Onglet | Pour qui | Contenu |
|---|---|---|
| Compte | tous | adresse mail (vérifiée par code), session ; version de CodeLab pour l'admin |
| Apparence | tous | thème, réglages du hub, notifications de cet appareil, « Installer CodeLab » |
| Mon hub | tous | applications affichées dans *son* hub ; catégories pour l'admin |
| Sécurité | tous | mot de passe, second facteur (TOTP), clés d'accès, appareils connectés ; sauvegardes et bilan de sécurité pour l'admin |
| E-mail et alertes | admin | serveur d'envoi, alertes par application, surveillance externe |
| Aide | admin | les commandes `codelab` du poste de développement, comme `codelab help` |

## 2. Applications

Détails : [`app-manager/README.md`](app-manager/README.md) et, côté développeur,
[`dev/AGENTS.md`](dev/AGENTS.md).

**Déclarer**

- **Ajouter un projet** à partir d'un dossier de `/workspace`. Le panneau ne crée jamais de projet.
  Dans le choix du dossier, celui d'une application déjà déclarée est grisé, avec son nom, et le
  serveur refuse de le reprendre ; les dossiers de Diagnostic et Messages n'apparaissent pas.
- **Détection automatique** des commandes de build et de lancement (Vite, Astro, Parcel, CRA, Angular,
  Next.js, Django, Flask, script `start`, page statique).
- **Nom libre, adresse dérivée** : `Mon Site` est servi sous `/mon-site/`. Un nom réservé par une
  route du panneau est refusé.
- **Renommer** une application : son adresse, ses droits et ses fichiers suivent.
- **Archiver** une application, depuis sa carte dans la page *Applications* (ou sa fiche) : elle s'arrête, quitte le hub et son
  adresse (qui répond comme une adresse inconnue), et prend le statut **« Archivée »**, au même rang
  que « En ligne » ou « Arrêtée » : la liste des applications la garde, et le filtre « Archivées »
  la retrouve. Sa carte porte « Désarchiver » (elle revient telle quelle, arrêtée) et « Supprimer » ;
  sa fiche dit quand elle a été archivée.
  - Au bout de 30 jours, **seule sa configuration est effacée** : commandes, port, visibilité,
    mémoire, droits des comptes, alertes. L'application reste, archivée, avec son nom, son dossier et
    sa description. Désarchivée ensuite, elle revient privée, avec un port et des commandes
    redétectées, à vérifier avant de la démarrer.
  - Le dossier du projet dans `/workspace` n'est jamais touché.
- **Description**, affichée sous le nom dans la tuile du hub, sur deux lignes : environ 45 caractères
  s'y voient, le reste au survol (140 au plus). La fiche le dit sous le champ, avec un compteur. Le
  nom passe toujours avant la description : un nom long prend un corps plus petit plutôt que d'être
  coupé.
- **Logo** déposé depuis la fiche (PNG, JPEG ou GIF, 512 Ko au plus), ou détecté dans le dossier
  (`icon.png`, `favicon.png`, `logo.png`…). À défaut, un avatar est généré.
- **Catégorie** pour ranger le hub. La catégorie **CodeLab**, posée d'office et non modifiable,
  regroupe les applications de la stack réservées à l'administrateur (Dagster, Mailpit, Messages,
  Diagnostic) ; elle ne se renomme pas, ne se supprime pas et ne se donne pas à un projet.
- **Vidéo de présentation** : si le projet a une `video/presentation.mp4` (faite par `codelab video`,
  voir § 6 ; une application privée se filme par le hub sans se connecter, grâce à un laissez-passer
  de tournage de dix minutes ; arrêtée, elle démarre d'elle-même), « Voir la présentation » dans le menu de sa tuile la lit dans une fenêtre, avec « Ouvrir
  l'application » en dessous. Servie avec les droits de l'application : un compte qui ne la voit pas
  ne voit pas sa vidéo. La fiche la montre (carte « Présentation ») et l'admin peut la masquer du hub.
  L'admin peut aussi **choisir le fichier** dans la fiche (« Fichier vidéo ») : toute vidéo du dossier
  du projet (`.mp4`, `.webm`, `.m4v`, `.mov` ; ni `node_modules`, ni dossiers cachés, ni liens qui
  sortent du projet), par exemple un rendu Remotion dans `out/`. Vide : `video/presentation.mp4`.

**Faire tourner**

- **Démarrer, arrêter, redémarrer.**
- **Build** à la demande. Pendant un build, « Démarrer » est grisé (« Build en cours… ») et le serveur
  refuse le démarrage : l'application partirait sur des dépendances à moitié installées.
- **Mises à jour** (administrateur) : le panneau note le commit que chaque lancement met en service
  (celui du dernier build quand il y en a un). Quand le dépôt du projet en a un plus récent (l'agent
  a commité depuis le poste), l'application est **à mettre à jour** :
  - un badge « Mise à jour » dans la liste des applications, « N à mettre à jour » sous le bonjour du
    hub, et le bouton **Mettre à jour** en tête de la fiche ;
  - la carte *Mises à jour* de la fiche dit combien de commits attendent, le message du dernier, la
    version en service, et la dernière mise à jour faite (réussie ou non, à la main ou seule) ;
  - **Mettre à jour**, c'est le build (s'il y en a un) puis le redémarrage. Le build tourne pendant
    que l'application sert encore : s'il échoue, elle garde sa version d'avant, et le dit ;
  - **Mettre à jour automatiquement** (une case de la carte, par application) : le panneau le fait
    seul, deux minutes après le dernier commit (un agent commite par rafales). Un échec n'est pas
    retenté sur le même commit, et l'administrateur reçoit une notification ;
  - les applications par défaut (Diagnostic, Messages) se mettent à jour avec CodeLab, pas ici.
- **Port interne attribué** automatiquement (`9101`–`9140`), passé à l'application dans `$PORT`.
  C'est ce port que montre la colonne « Port » (au survol : « Port interne ») ; tous les visiteurs
  passent par le `9002`, qui le relaie. Pour Dagster et Mailpit, c'est leur port public (`3000`,
  `8025`). Une application inscrite sur le `9001` ou le `9002` (ceux du panneau) reçoit un port de la
  plage au démarrage du panneau ; un autre port hors plage, déclaré à la main, reste tel quel. Les
  commandes proposées écoutent sur `127.0.0.1` ; une application qui écoute sur toutes les
  interfaces (`0.0.0.0`) le voit signalé dans sa fiche, parce que les autres conteneurs la
  joindraient sans connexion.
- **Reprise au redémarrage** du panneau : une application active est relancée.
- **Redémarrage automatique** après un crash, 5 fois au plus en 10 minutes. Au-delà, la pastille
  passe en « boucle de crash ».
- **Dagster et Mailpit** tournent dans leurs propres conteneurs : le panneau ne mesure que les
  applications qu'il lance, et leurs cartes le disent (`docker stats codelab-dagster` donne leur
  charge). Les mesurer d'ici demanderait le socket Docker, qui donnerait la main sur toute la machine.
- **Sonde d'écoute** toutes les 10 s : « Ne répond pas » si rien n'écoute sur le port.
- **Limite mémoire** optionnelle par application.
- **Isolation** : un uid par application, une vue de `/workspace` réduite à son propre projet, un
  `/tmp` à elle.
- **Variables reçues** : Postgres, Redis, Mailpit, identité SSO, `PORT`, `CODELAB_APP`.

**Observer**

- **Liste des applications** : une recherche (nom, description, catégorie, port), des filtres par
  état (en ligne, arrêtées, à surveiller), visibilité et catégorie, un tri par nom, état,
  visibilité, port, CPU ou mémoire. Deux affichages, retenus par navigateur : des cartes (état,
  jauges CPU et mémoire, démarrer/arrêter) ou une liste dont chaque colonne se trie d'un clic.
- **Fiche d'une application**, en six onglets :

  | Onglet | Contenu |
  |---|---|
  | Général | état, port, dossier, commandes, ressources du moment, vidéo de présentation |
  | Métriques | CPU et mémoire sur les deux dernières minutes |
  | Journal | flux en direct, avec filtre |
  | Activité | ouvertures, comptes qui s'en servent, dernières ouvertures |
  | Accès | autoriser ou retirer chaque compte d'une case (recherche au-delà de six comptes) |
  | Configuration | description, commandes, limite mémoire, visibilité, logo, suppression |

- **Journaux** : rotation à 2 Mo, flux en direct plafonné pour ne pas bloquer le panneau.
- **La cause d'une panne, en clair** : une application qui plante au lancement, redémarre en boucle,
  s'arrête seule ou ne répond pas sur son port montre en tête de sa fiche les dernières lignes de son
  journal (les lignes d'erreur en rouge) et quoi faire.
- **En-tête de fiche collé en haut** sur grand écran : Démarrer, Arrêter et Redémarrer restent à
  portée pendant qu'on fait défiler.

**Partager**

- **Visibilité**, trois choix :
  - *Privée* : comptes autorisés seulement.
  - *Réseau local* : ouverte sans connexion depuis chez toi ; depuis internet (Tailscale Funnel
    compris), privée.
  - *Publique* : lien partageable, possible seulement quand Tailscale Funnel est allumé (l'adresse
    publique du serveur).

  Funnel éteint, le bouton de la fiche propose « Ouvrir au réseau local ».
- **Se connecter avec CodeLab** (SSO) : l'application reconnaît la personne sans formulaire, grâce
  aux modules `codelab_auth.py` et `codelab-auth.js`.

**Comme une vraie application**

- **Le bouton « ← CodeLab »**, posé sur chaque page, est replié par défaut : une flèche au bord
  gauche de l'écran, en bas (30 × 46 px). Un appui le déplie ; il n'a pas de bouton pour se
  replier : faute d'appui, il se replie seul au bout de 10 secondes. L'application garde sa place.
  Messages, Mailpit et Dagster portent le même.
- **Ouverte depuis le hub installé**, l'application suit **son manifeste**, comme le ferait le
  système : son fond et sa barre peignent l'écran avant sa première image, et son orientation
  (paysage, libre) tourne l'écran sur Android. Sur iPhone, l'écran suit le verrou du Centre de
  contrôle : iOS ne laisse aucune page web le tourner. Sans manifeste à elle, celui que le panneau
  lui fournit sert.

**Applications par défaut**

- **Dagster**, **Diagnostic**, **Mailpit** et **Messages** ont leur tuile, réservée à l'administrateur.
- **Elles ne s'accordent pas** : dans la fiche d'un compte, leur case est grisée (« Réservée à
  l'administrateur ») ; le serveur ne garde pas ce droit, ni depuis la fiche, ni dans une invitation,
  et ignore celui qu'une version plus ancienne aurait enregistré.
- Elles ne se configurent pas, ne s'arrêtent pas et ne se suppriment pas : le panneau les remet en
  route à chaque tour.
- Chaque compte peut les ranger hors de son hub.

## 3. Comptes et accès

Détails : [`SECURITE.md`](SECURITE.md) et [`app-manager/README.md`](app-manager/README.md).

- **Deux rôles** : administrateur et utilisateur.
- **Valider sur mon téléphone** (comptes utilisateurs) : sur un ordinateur sans Face ID ni Windows
  Hello, le second facteur est un appui sur un appareil déjà connecté et abonné aux notifications.
  Après le mot de passe, l'écran affiche un nombre à deux chiffres ; sur le téléphone, la
  notification ouvre une page qui en propose trois. Le bon nombre ouvre la session, et un mauvais la
  refuse. *Ce n'est pas moi* refuse aussi. La demande vaut deux minutes, une fois. Ce moyen apparaît
  dès qu'un appareil du compte a activé les notifications (Paramètres > Apparence).
- **Créer son compte avec Face ID** (iPhone, iPad, Mac, Android) : sur la page d'invitation, après
  le nom, le bouton *Créer mon compte avec Face ID* (ou *avec ton empreinte*) crée le compte et sa
  clé d'accès d'un geste, sans mot de passe à choisir ni QR code. Il n'apparaît qu'en HTTPS, par un
  nom de domaine, par exemple l'adresse Tailscale : en `http://` sur une adresse IP, le navigateur
  refuse les clés d'accès. Le compte n'a pas de mot de passe connu ; *Mot de passe oublié* en donne
  un à qui en veut.
- **Appareils connectés** (*Paramètres > Sécurité*, chaque compte) : où le compte est ouvert (« Safari
  sur iPhone », adresse, dernière activité, « Cet appareil »), un bouton pour déconnecter chacun, et
  « Déconnecter les autres appareils ». Téléphone perdu : on le coupe sans changer de mot de passe.
  Changer de mot de passe ou retirer ses clés d'accès ferme aussi les autres appareils.
  **Une ligne par appareil**, pas par session : se reconnecter sur le même navigateur remplace sa
  session précédente. Une session terminée (sans activité depuis trois jours) quitte la liste.
- **Profil** (*Paramètres > Compte*, comptes utilisateurs) : prénom et nom (facultatif), côte à
  côte sur ordinateur. Le compte d'administration garde son nom et n'a pas cette carte. Le prénom
  remplace l'identifiant dans le bonjour du hub, le nom complet dans l'en-tête et dans la liste des
  comptes de l'administrateur ; on se connecte toujours avec son identifiant.
- **Session** (*Paramètres > Compte*, carte toujours dépliée) : « Déconnexion », et pour un compte
  utilisateur « Supprimer mon compte ». La suppression demande le mot de passe, ferme le compte tout
  de suite sur tous ses appareils et prévient par mail (adresse vérifiée). Les données sont effacées
  30 jours plus tard : fiche, adresse, clés d'accès, appareils, notifications, préférences, messages
  et pièces jointes, lignes du journal. D'ici là, se reconnecter ne montre qu'une page, avec la date,
  « Annuler la suppression » et « Me déconnecter ». L'administrateur voit « Suppression le … » dans
  la liste des comptes. Le compte d'administration ne se supprime pas.
- **Invitation par mail.** La personne choisit elle-même son nom et son mot de passe. Le lien est
  aussi affiché à l'administrateur ; il peut être renvoyé ou annulé.
- **Création directe** d'un compte par l'administrateur.
- **Fiche d'un compte** :
  - adresse mail et mot de passe ;
  - applications autorisées ;
  - suspension ;
  - remise à zéro du second facteur, retrait des clés d'accès ;
  - ses appareils connectés, et « Déconnecter tous ses appareils » (sans toucher au mot de passe) ;
  - suppression, qui emporte les clés d'accès.
- **Deux filtres sur la liste** : par personne, ou par application (« qui a accès à… »).
- **Connexion par Face ID / Touch ID** (clé d'accès) : un bouton en tête de la page de connexion,
  qui vaut mot de passe et second facteur ; aucun code à saisir. Il demande le panneau en HTTPS, par
  son nom de domaine : sinon la page dit pourquoi il n'est pas proposé.
- **Second facteur obligatoire**, deux méthodes indépendantes, sans HTTPS :
  - un **code par mail** (comptes avec adresse vérifiée, et l'administrateur à son adresse
    d'alerte), saisi dans six cases : un code collé ou proposé par le clavier les remplit d'un coup,
    le sixième chiffre valide, « Renvoyer le code » attend une minute ; le mail le montre en grand ;
  - le code de l'**application d'authentification** (TOTP). Chaque compte l'ajoute ou la retire
    lui-même dans *Paramètres > Sécurité* (retrait par un code valide, jamais s'il est le seul
    second facteur) ;
  - en HTTPS, **Face ID / Touch ID** en plus, si le compte en a une clé.

  La méthode proposée est **la dernière utilisée** par le compte (le mail sans historique) ; ce
  n'est pas un réglage. « Essayer une autre méthode » déplie les autres : choisir l'application
  n'envoie aucun mail. **Seul le code de la méthode affichée est accepté** : celui du mail ne passe
  pas sur l'écran de l'application, et inversement.
- **Remplissage automatique sur iPhone** : la page de connexion est un vrai formulaire. Safari
  propose d'enregistrer le mot de passe, le remplit, et suggère le code reçu par mail ou le code de
  validation gardé dans Mots de passe.
- **Mot de passe oublié** par code mail, si le compte a aussi un autre facteur.
- **Journal des accès** paginé (25 ou 50 lignes), filtrable, avec une **carte de chaleur** sur un an
  (*Ouvertures d'applications*). Survoler une case, ou l'appuyer au doigt, ouvre son détail en
  chiffres : le jour en toutes lettres, le total, puis les ouvertures **par utilisateur** et **par
  application**, de la plus grande à la plus petite (cinq lignes, puis « N autres »). Les visiteurs
  sans compte apparaissent comme « Visiteur anonyme ».
- **Durée de conservation du journal** (*Paramètres › Sécurité*) : 3, 6, 12 (par défaut) ou 24 mois,
  ou sans limite. Ce qui dépasse s'efface chaque jour, ici et dans Postgres ; raccourcir la durée
  demande confirmation et efface tout de suite.
- **Copie de l'historique dans Postgres** (base `codelab`) pour les requêtes longues.

## 4. Mails et alertes

Détails : [`mailpit/README.md`](mailpit/README.md).

**Mailpit**

- **Tous les mails passent par Mailpit** et s'y relisent : ceux des applications, ceux du panneau
  (alertes, messages à l'administrateur) et les alertes d'échec Dagster.
- **Sauf les mails de sécurité**, envoyés en direct par le serveur d'envoi et jamais gardés dans
  Mailpit : codes de vérification, de connexion et de réinitialisation du mot de passe, liens
  d'invitation, alerte de connexion administrateur depuis une adresse inconnue. Sans serveur d'envoi
  réglé, ils ne partent pas.
- **Historique** : les 500 derniers mails, un mois au plus, relisibles dans une interface au style de
  CodeLab (`:8025`, administrateur).
- **Relais** par le serveur d'envoi de *Paramètres > E-mail* (un compte Gmail suffit).
- **Les applications envoient par le hub par défaut**, sans identifiants : `MAIL_HOST`, `MAIL_PORT`, et
  les mêmes sous les noms usuels (`SMTP_HOST`, `EMAIL_HOST`…). Un serveur propre au projet se règle
  dans son `.env` : dès qu'il y nomme un hôte (`SMTP_HOST`, `EMAIL_HOST`, `MAIL_HOST`…), le projet ne
  reçoit plus aucune variable du relais, et seul son `.env` décide, port compris.
- **Plafond d'envoi** : au-delà de 50 mails par heure ou 200 par jour, les mails sont gardés sans être
  envoyés.
- **Mode test** : tout est gardé, rien ne part.
- **Deux configurations d'envoi** :
  - celle d'origine, dans `credentials.env` ;
  - une personnalisée, saisie dans le panneau. Elle est essayée avant d'être enregistrée, et en cas
    d'échec, les mails repartent par celle d'origine.

**Alertes**

- Une application qui ne redémarre plus, puis son retour. Le mail contient les 25 dernières lignes du
  journal.
- Des destinataires propres à chaque application ; l'adresse d'alerte de l'administrateur s'ajoute
  toujours.
- Une connexion administrateur depuis une adresse IP inconnue.
- Chaque run Dagster en échec (capteur `alerte_mail_echec`), dont l'audit des dépendances.
- Surveillance externe : un appel à healthchecks.io toutes les 5 minutes.

## 5. Messages : boîte de réception, projets, planning, feuille de route

Une application du hub, au même rang que Dagster, Mailpit et le diagnostic, réservée à
l'administrateur. Sa tuile (deux bulles de conversation) porte le nombre de messages non lus.

C'est un projet à part entière, comme le Diagnostic : son dossier (`/workspace/messages`), son
processus, sa base Postgres, et le port des applications, avec le ruban « ← CodeLab » de toutes les
applications. Le hub y écrit pour chaque compte ; l'application ne s'arrête pas et ne se supprime
pas. Les messages, tâches et projets d'une installation plus ancienne y passent d'eux-mêmes au
premier démarrage (voir [`workspace/messages/README.md`](workspace/messages/README.md)).
Si elle redémarre, le hub dit « Messages ne répond pas pour l'instant » et l'envoi se refait un instant
plus tard.

- **Écrire un message** (tout compte) : dans **Messages** (`/messages`), qui s'ouvre comme une
  application depuis sa tuile du hub (son icône, le retour au hub en tête ; ni onglet des paramètres
  ni entrée de menu), ou le widget « Écrire à l'administrateur », en choisissant le sujet : **améliorer le hub**, **une idée de
  nouveau projet**, ou **améliorer une application existante** (laquelle). Un message qui arrive
  s'annonce dans le coin du panneau de l'administrateur.
- **Joindre des captures et des maquettes** (jusqu'à 6 par message, 10 Mo chacune) : images (PNG,
  JPEG, WebP, GIF) ou PDF, reconnus à leur contenu (pas de SVG). Par le sélecteur de fichiers du
  système (Photos et l'appareil photo sur iPhone), en collant une capture dans le message, ou en la
  glissant dessus. Un message peut n'être qu'une maquette. Les pièces s'ouvrent dans le navigateur ;
  seuls l'administrateur et l'auteur y ont accès, et elles partent avec le message.
- **Exporter un projet** (*Exporter*, en tête d'un projet) : un ZIP avec `projet.md` (description,
  tâches dans l'ordre du planning avec sous-tâches et notes, messages, maquettes en images),
  `projet.json`, et les pièces jointes dans `pieces/`.
- **Suivre ses messages** (comptes utilisateurs) : *Messages > Mes messages* montre où en
  est chacun, sur une frise **Envoyé → Lu (ou À l'étude) → Planifié → En cours → Réalisé**, ou
  **Non retenu**. L'étape se déduit de ce que fait l'administrateur dans Messages (lire, mettre à
  l'étude, accepter, refuser, en faire des tâches ou un projet, les cocher) : rien de plus à remplir.
  - On y voit le projet, les tâches nées du message (titre et coche seulement), la date prévue s'il
    y en a une, et la date de réalisation.
  - Un message qui a avancé depuis la dernière visite est mis en avant, et la tuile *Messages* du
    hub porte leur nombre (ainsi que l'icône de l'application installée) ; ouvrir la liste les
    marque vus.
  - La tuile se range, se déplace et se masque comme une application (*Paramètres > Mon hub*
    pour la remettre). Elle ouvre la page du panneau, jamais l'application Messages de
    l'administrateur.
  - Le widget Bento « Mes messages » résume le tout sur le hub (dans la composition par défaut).
  - Un compte ne voit que ses propres messages.
- **Boîte de réception** : à classer, tous, archivés ; filtre par sujet et recherche.
  - Les messages se rangent à la main (glisser par la poignée, ou flèches ↑ ↓ au clavier) ; un message
    neuf arrive en tête.
  - Chacun se range dans un projet (existant ou créé à la volée), devient une tâche, s'archive ou se
    supprime (avec confirmation).
  - **Regrouper** : plusieurs messages choisis forment un projet, neuf ou existant. Le panneau
    **suggère** les messages qui semblent parler de la même chose (mots communs) ; une suggestion
    s'accepte ou s'ignore.
- **Planning** : toutes les tâches ouvertes, dans l'ordre où on veut les
  faire. **La priorité est la place dans la liste**, pas une étiquette d'urgence.
  - Glisser (ou ↑ ↓) pour réordonner ; filtre par projet ; ajout rapide d'une tâche.
  - Une tâche a une **date prévue facultative** et une **durée** en jours ouvrés (1 par défaut).
  - Une fiche par tâche : titre, projet, date, durée, notes, sous-tâches, message d'origine.
  - **Scinder** une tâche en plusieurs (une ligne par tâche, sous-tâches reprises au besoin) : les
    nouvelles la suivent dans le planning, la durée se partage.
  - Cocher une tâche la marque faite et date sa fin ; les tâches faites se replient en bas.
- **Feuille de route** : le planning posé sur un calendrier de jours ouvrés.
  - *Aujourd'hui* : en retard, aujourd'hui, ensuite, fait aujourd'hui.
  - *Semaines* : huit semaines, du lundi au vendredi, chaque tâche sur ses jours.
  - *Mois* : une frise sur 1, 3, 6 ou 12 mois, une ligne par projet.
  - Une tâche datée se place à sa date ; les tâches sans date se suivent dans l'ordre du planning à
    partir d'aujourd'hui. **Tant qu'une tâche n'est pas cochée, elle glisse avec le temps** : une
    date dépassée la ramène à aujourd'hui, marquée « en retard ».
- **Projets** (listés dans la barre latérale) : leurs tâches (dans l'ordre du
  planning, réordonnables), leurs messages, leur avancement, leur étape (*idée*, *en construction*,
  *réalisé*) et l'application liée. Supprimer un projet ne perd rien : ses tâches passent dans
  « Général », ses messages redeviennent à classer.
- **Au téléphone et sur une tablette en portrait** : les actions de l'en-tête (*Exporter*,
  *Modifier*, *+ Tâche*) passent sous le titre, sur toute la largeur ; les listes déroulantes, les
  boutons et les icônes (archiver, supprimer) ont la même hauteur et la même texture que ceux du
  panneau, et la liste ne se repeint pas sous un doigt posé.

## 6. Poste de développement

`ssh vscode@<serveur> -p 2222` — détails : [`dev/README.md`](dev/README.md).

**Accès**

- **SSH par clé uniquement.** Un fichier de clé publique par machine dans `config/ssh/authorized_keys.d/`.
- **Empreinte stable** : les clés hôte survivent aux mises à jour d'image.
- **VS Code Remote-SSH** : le serveur VS Code et ses extensions sont conservés. D'autres
  extensions s'ajoutent dans le compose.
- **VS Code allégé pour tenir avec les agents** : le poste règle d'office, sur sa machine, ce qui
  n'a pas à être surveillé ni fouillé (les conversations de Claude Code et de Codex, `node_modules`,
  les environnements Python, `vendor`) et borne le serveur TypeScript à 768 Mo. Un réglage déjà posé
  n'est jamais changé.
- **La mémoire du poste, surveillée** : chaque processus que le noyau tue faute de mémoire (VS Code
  redémarre, l'agent s'arrête) s'inscrit dans `docker logs codelab-dev` avec les plus gros
  consommateurs, et dans la sonde « mémoire du poste » du Diagnostic ; `codelab memory` en fait le
  relevé à la demande.
- **Une base, un compte** : le poste n'a pas le compte administrateur de Postgres. Dans le dossier
  d'un projet, le terminal (et donc un agent de code) a le compte de sa base, et lui seul ; les
  autres bases et celles de la stack le refusent. Database Client (Postgres, Redis) est installé
  d'office dans VS Code, avec des connexions à créer à la main ; SQLTools ne l'est plus.

**Prêt à l'emploi**

- **Outils installés** : Python 3.13, Node et npm, git, `psql`, `codex`, `dagster`. Les outils des
  vidéos (Chromium, Piper et sa voix française, ffmpeg) s'installent au premier `codelab video` :
  quelques minutes et environ 700 Mo, une seule fois, gardés d'une mise à jour à l'autre. L'image
  du poste en est allégée d'environ 1,1 Go.
- **Connexions déjà configurées** : `psql`, `psycopg.connect()` et `redis-cli -h codelab-redis`
  marchent sans argument.
- **Git** : la configuration globale survit aux mises à jour. Les clés restent sur ton poste (`ssh -A`).

**Outil `codelab`**

| Commande | Effet |
|---|---|
| `codelab create <nom> [--sans-db]` | crée le projet complet : dossier, git, `.gitignore`, `README.md`, `AGENTS.md`, `CLAUDE.md`, les modules `codelab_auth` et `codelab_web`, et sa base de données ; depuis le terminal de VS Code, l'ouvre dans une nouvelle fenêtre, à sa racine (`--sans-ouvrir` pour s'en passer) |
| `codelab update [projet] [--tous]` | met un projet existant à jour (manuel de l'agent, `CLAUDE.md`, modules, `.gitignore`, base) sans rien effacer ; `--tous` pour chaque projet, à lancer après une mise à jour de CodeLab |
| `codelab video [projet]` | la vidéo de présentation, en un geste depuis le terminal de VS Code : pose au besoin un scénario (`video/scenario.mjs`, un tour automatique de l'application, rien à remplir), le joue dans Chromium, ajoute une voix off française et l'habille comme une pub (titre animé, application dans une fenêtre sur fond vivant, sous-titres, carton de fin, musique composée sur place) dans `video/presentation.mp4` |
| `codelab memory` | quand VS Code ou un agent redémarre sans cesse : le plafond mémoire du poste, l'utilisé et le pic, les processus tués faute de mémoire (et quand), les plus gros consommateurs par famille (VS Code, Claude Code, Codex, serveurs de langage…) |
| `codelab help [commande]` | toutes les commandes (aide en anglais) ; aussi dans *Paramètres > Aide*, pour l'administrateur |
| `codelab db <nom>` | outil plus fin appelé par `create` et `update` : la base seule |

**Raccourcis et agents**

- **Agents de code** : Codex (compte ChatGPT) et Claude Code lisent le même manuel, `AGENTS.md`.
- **Vidéos sans IA côté CodeLab** : le scénario est du code du projet, qu'un agent de code peut
  écrire ; le tournage, la voix (Piper), l'habillage, la musique et le montage (ffmpeg) tournent sur
  le poste, hors ligne (seul le premier tournage télécharge les outils). L'accroche du titre reprend la description de la tuile si le scénario n'en
  donne pas.

## 7. Projets et Dagster

Détails : [`workspace/README.md`](workspace/README.md) et [`dagster/README.md`](dagster/README.md).

- **Un projet est un dossier** de `/workspace`. Il n'y a aucun registre central.
- **Une base Postgres par projet**, nommée comme le dossier, avec un schéma `dagster`. **pgvector** y
  est installé d'office.
- **Redis partagé** : cache, sessions, files de tâches. Préfixer ses clés par le nom de l'application.
- **Configuration en couches** : l'environnement du conteneur, puis `credentials.env`, puis le `.env`
  du projet, qui l'emporte.
- **Dagster** découvre seul tout `definitions.py` qui expose `defs`. Un projet qui ne se charge pas
  est ignoré sans gêner les autres.
- **Dépendances isolées par projet**, sur demande : un fichier `requirements-dagster.txt` donne au
  projet son propre environnement Python.
- **Interface Dagster** sur `:3000`, avec la session d'administration du panneau.
- **Audit hebdomadaire des dépendances** : les versions figées de chaque projet sont confrontées à la
  base OSV.

## 8. Données, sauvegardes, restauration

Détails : [`postgres/README.md`](postgres/README.md).

- **Une base, un compte.** Chaque base de projet a son propre compte Postgres, seul (avec
  l'administrateur) à pouvoir s'y connecter ; une application ne reçoit que le compte de sa base,
  et le panneau la crée au lancement si elle manque. Les bases de la stack (`dagster`, `codelab`)
  sont réservées à l'administrateur. Limite : Dagster garde le compte administrateur.

| Sauvegarde | Fréquence | Gardées | Écrite par |
|---|---|---|---|
| Chaque base Postgres (`base-<nom>-<date>.dump`) | quotidienne | la dernière | `codelab-postgres` |
| État du panneau (`panneau-<date>.tar.gz`) | quotidienne | la dernière | `codelab-app-manager` |
| Code de `/workspace` (`workspace-<date>.tar.gz`) | hebdomadaire | la dernière | `codelab-app-manager` |

- **La dernière seule**, pour ne pas encombrer le disque. L'ancienne ne part qu'une fois la nouvelle
  écrite et relue : il en reste toujours une valide. Copie-la ailleurs pour remonter plus loin.
- **Chaque archive est relue** avant d'être gardée.
- **Restauration d'essai** quotidienne de chaque base dans une base jetable, supprimée aussitôt et
  aussi au démarrage de Postgres (un essai interrompu ne laisse plus de copie). Une base n'est
  essayée que s'il reste sa taille plus 512 Mo de libre ; sinon l'essai est sauté, et le Diagnostic
  le dit. La première sauvegarde part dès que Postgres répond, et non 24 h après chaque démarrage.
- **CodeLab fait de la place tout seul** :

  | Quoi | Quand | Ce qui part |
  |---|---|---|
  | Serveur VS Code (`vscode-server`) | au démarrage du poste | les serveurs au-delà des deux plus récents, les versions d'extension que VS Code n'utilise plus, les paquets déjà installés, les journaux de plus de 7 jours |
  | Historique de Dagster | le dimanche | les runs terminés de plus de 30 jours ; la première fois, la base est compactée |
  | Journaux des applications | toutes les 10 s, application en marche | au-delà de 2 Mo, la fin passe dans `.log.1`, le journal repart de zéro |
  | Caches de build (npm, pip) | une fois par jour, jamais pendant un build | ceux d'une application qui dépassent 256 Mo |
  | Images Docker | à chaque mise à jour (commandes de *Paramètres > Compte*) | celles de la version d'avant, après la recréation des conteneurs |
- **Procédures de restauration** écrites, commandes comprises.
- **Toutes les données vivent hors des conteneurs**, dans `/DATA/AppData/codelab/` : elles survivent
  aux mises à jour.
- **Sauvegardes dans le panneau** (*Paramètres > Sécurité*, administrateur) : la date de la dernière,
  le téléchargement de la plus récente du panneau et des projets, et une **alerte tant qu'aucune copie
  n'est sortie du serveur depuis 7 jours** (un disque qui lâche emporterait tout). Télécharger une
  archive l'éteint, comme la case « Je copie déjà ce dossier ailleurs ».

## 9. Diagnostic

Détails : [`workspace/diagnostic/README.md`](workspace/diagnostic/README.md).

- **Page d'état des lieux** (`:9002/diagnostic/`), en lecture seule :
  - les services se parlent-ils ?
  - ce qui doit être fermé l'est-il ?
  - sauvegardes, disque, applications, exposition ;
  - la mémoire du poste de développement : les processus tués faute de mémoire ces sept derniers
    jours (VS Code et ses agents redémarrent), et les plus gros consommateurs.
- **À la manière de CleanMyMac** : une colonne de rubriques (Services, Données, Sécurité,
  Applications, Ressources), chacune marquée d'un point de couleur selon son pire état, un grand
  anneau du nombre de sondes vertes et un bouton rond « Analyser » qui lance la vérification
  approfondie. Une rubrique s'ouvre seule, à la place de l'analyse ; sur téléphone, la colonne
  devient une rangée qui défile.
- **Trois rangs** : échec, alerte, sans objet. Seul l'échec fait tomber le run Dagster, donc partir un
  mail.
- **Vérification approfondie** (`/tests`) : écrit puis relit en base, traverse le proxy, lance la
  suite de régression.
- **Six pentests**, dans la rubrique Sécurité de la vérification approfondie. Ils attaquent le panneau
  comme un visiteur du réseau sans compte, et échouent si l'attaque passe :
  - routes d'administration sans session, puis avec un cookie inventé ;
  - en-têtes de sécurité (CSP, clickjacking, cookies) ;
  - traversée de chemin vers `/etc/passwd` ou `credentials.env` ;
  - en-tête Host falsifié ;
  - laissez-passer de tournage falsifié ;
  - limitation des essais de connexion.

  Aucun ne modifie l'installation. Le dernier met l'adresse du diagnostic en pause cinq minutes, sous
  le nom inventé `pentest-diagnostic`.
- **Même sondes côté Dagster**, toutes les heures.
- **Projet modèle** à copier pour démarrer un projet.

## 10. Exposition sur Internet

- **Tailscale Funnel**, la seule porte vers internet. Paramètres > Sécurité > *Accès depuis internet*, un
  interrupteur (administrateur). Le panneau fait tourner Tailscale et publie, gratuitement et sans
  rien ouvrir sur la box :
  - le panneau sur `https://<machine>.<ton réseau>.ts.net`, et les applications sur le même nom
    en `:8443` ;
  - une adresse **fixe** : elle survit aux redémarrages, et ne change qu'avec le nom de la machine
    (champ *Nom de la machine*, `codelab` par défaut) ;
  - la carte montre les deux adresses, et sur demande (bouton *Afficher le QR code*) le QR code de
    celle du panneau. L'administrateur reçoit l'adresse par mail quand elle est prête.

  À faire une fois sur tailscale.com, avec un compte gratuit :
  1. activer *HTTPS* (page DNS) ;
  2. autoriser *Funnel* (Access controls) ;
  3. créer une clé d'authentification (Settings > Keys), puis la coller dans la carte.

  Si un réglage manque, la carte affiche le message de Tailscale, qui dit lequel.

  Ce qui passe par Funnel :
  - les comptes utilisateurs s'y connectent et ouvrent leurs applications ; Face ID / Touch ID s'y
    active ;
  - les applications publiques sont visibles de tout internet ;
  - l'administration reste réservée au réseau local.

  *Déconnecter la machine* la retire du réseau Tailscale et oublie la clé.

  Accès allumé, **les liens d'invitation portent l'adresse Tailscale** : un nouvel utilisateur
  peut l'ouvrir de n'importe où, même si l'invitation part du réseau local.

## 11. Installation et mise à jour

Détails : [`README.md`](README.md).

- **Un seul fichier compose.** Une variante pour les interfaces de type CasaOS existe :
  `docker-compose-casaos.yml`.
- **Secrets générés au premier démarrage** dans `credentials.env`, un bloc par service.
- **Images publiées sur GHCR** : `latest` à chaque fusion, version `X.Y.Z` à chaque tag `vX.Y.Z`,
  reconstruction hebdomadaire.
- **Version installée** (*Paramètres > Compte*, administrateur) : le commit de l'image et sa date, un
  lien vers les nouveautés depuis cette version sur GitHub, et les commandes de mise à jour à copier
  d'un clic. Elles finissent par `docker image prune -f`, une fois les conteneurs recréés : les
  images de la version d'avant ne s'empilent plus sur le disque. **Le panneau ne contacte jamais GitHub** de lui-même (aucun appel sortant) : le lien
  s'ouvre dans le navigateur, si on le choisit. Il ne se met pas non plus à jour tout seul.
- **Squelette de `/workspace`** déposé au premier démarrage. Ses fichiers non modifiés sont mis à jour
  automatiquement.
