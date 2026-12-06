// fabriquer.mjs -- la video de presentation d'un projet, sans IA.
//
// Lance par « codelab video <projet> ». Lit video/scenario.mjs dans le
// projet, le joue dans un vrai navigateur (Chromium, par Playwright) en
// filmant l'ecran, synthetise la voix off en local (Piper, si elle est
// installee), l'habille (habillage.mjs) puis monte le tout avec ffmpeg :
//
//   titre anime  ->  la demonstration, dans une fenetre sur fond vivant,
//                    sous-titree  ->  carton de fin ; musique composee sur
//                    place (ou video/musique.mp3), effacee sous la voix
//
// Sorties, dans le dossier video/ du projet :
//   presentation.mp4   H.264 + AAC, 1920x1080, lisible partout (faststart)
//   affiche.jpg        une image de la demonstration, pour le lecteur
//
// Rien ne sort du serveur : ni le navigateur, ni la voix, ni le montage
// n'appellent un service en ligne. Seule la premiere fois, « codelab video »
// telecharge les outils (voir « les outils de la video » dans dev/codelab).
// Le panneau montre ensuite le fichier dans le hub (bouton de lecture sur la
// tuile de l'application).

import { spawnSync } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { homedir, tmpdir } from "node:os";
import { basename, join, resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { createRequire } from "node:module";
import { DUREE_FIN, DUREE_INTRO, IPS, POS_FOND_FFMPEG, composer, pieces, preparer, sousTitres, titreEtFin }
  from "./habillage.mjs";

const require = createRequire(import.meta.url);
const { chromium } = require("playwright");

const OUTILS = fileURLToPath(new URL(".", import.meta.url));
// La voix, ffmpeg, piper et Chromium : installes au premier tournage par
// « codelab video », qui donne ici leurs chemins (CODELAB_VOIX, PATH,
// PLAYWRIGHT_BROWSERS_PATH). Lance a la main, sans la voix : pas de voix off.
const VOIX = process.env.CODELAB_VOIX || "";

function dire(texte) { console.log(`[codelab video] ${texte}`); }
// Un champ mot de passe dans la premiere page : l'application demande ses
// propres identifiants (voir le tournage).
function formulaireDeConnexion(html) {
  return /<input\b[^>]*\btype\s*=\s*["']?password\b/i.test(String(html || "").slice(0, 400000));
}
function echouer(texte) { console.error(`codelab video: ${texte}`); process.exit(1); }
function lancer(cmd, args, options = {}) {
  const r = spawnSync(cmd, args, { encoding: "utf-8", ...options });
  if (r.error) throw new Error(`${cmd} : ${r.error.message}`);
  // UN PROCESSUS TUE NE DIT RIEN. Vecu : « ffmpeg a echoue : » suivi de
  // rien. Tue par un signal, il n'ecrit rien sur stderr : on nomme le
  // signal, et pour SIGKILL la cause presque toujours en jeu, la limite de
  // memoire du conteneur (mem_limit de codelab-dev).
  if (r.signal) {
    throw new Error(`${cmd} a ete arrete par ${r.signal}` + (r.signal === "SIGKILL"
      ? " : memoire du conteneur epuisee, le plus souvent. Ferme ce qui en prend (onglets VS Code, " +
        "autres agents) puis relance."
      : "."));
  }
  if (r.status !== 0) {
    const message = (r.stderr || "").trim().slice(-1500) || `aucun message (code ${r.status})`;
    throw new Error(`${cmd} a echoue :\n${message}`);
  }
  return r.stdout;
}
// LA DUREE, PAR FFMPEG SEUL. Le ffmpeg installe au premier tournage
// (imageio-ffmpeg, statique : voir « les outils de la video » dans
// dev/codelab) vient sans ffprobe. « ffmpeg -i » ecrit la meme duree que
// ffprobe (celle du conteneur) avant de se plaindre qu'il manque une
// sortie ; sans elle (« N/A »), le fichier est lu jusqu'au bout et la
// derniere position compte.
function enSecondes(h, m, s) { return Number(h) * 3600 + Number(m) * 60 + Number(s); }
function duree(fichier) {
  const entete = spawnSync("ffmpeg", ["-hide_banner", "-i", fichier], { encoding: "utf-8" });
  if (entete.error) throw new Error(`ffmpeg : ${entete.error.message}`);
  const d = /Duration: (\d+):(\d+):(\d+(?:\.\d+)?)/.exec(entete.stderr || "");
  if (d) return enSecondes(d[1], d[2], d[3]);
  const lu = spawnSync("ffmpeg", ["-hide_banner", "-nostdin", "-i", fichier, "-f", "null", "-"],
                       { encoding: "utf-8" });
  const temps = [...(lu.stderr || "").matchAll(/time=(\d+):(\d+):(\d+(?:\.\d+)?)/g)].pop();
  return temps ? enSecondes(temps[1], temps[2], temps[3]) : 0;
}
const attendre = s => new Promise(r => setTimeout(r, Math.max(0, s) * 1000));

// --------------------------------- le scenario ---------------------------------

const dossier = resolve(process.argv[2] || ".");
const fichierScenario = join(dossier, "video", "scenario.mjs");
if (!existsSync(fichierScenario)) echouer(`${fichierScenario} introuvable.`);
const scenario = (await import(pathToFileURL(fichierScenario).href + `?t=${Date.now()}`)).default;
if (!scenario || !Array.isArray(scenario.etapes) || !scenario.etapes.length)
  echouer("le scenario doit exporter par defaut { titre, adresse, etapes: [...] }.");
// L'ADRESSE, AVANT TOUT LE RESTE. Vecu : « apiRequestContext.post: connect
// ECONNREFUSED ::1:8000 ». Deux causes, chacune a dire clairement :
//  - « localhost » : Node le resout d'abord en IPv6 (::1), alors que les
//    applications ecoutent en IPv4 (127.0.0.1 ou 0.0.0.0, comme uvicorn par
//    defaut). On vise donc 127.0.0.1, ce que « localhost » voulait dire ;
//  - l'application arretee : on le verifie ici, en quelques secondes,
//    plutot qu'apres la voix off et au milieu de la premiere etape.
const HUB_INTERNE = process.env.CODELAB_VIDEO_HUB || "codelab-app-manager:9002";
async function repond(url) {
  try { await fetch(url, { redirect: "manual", signal: AbortSignal.timeout(5000) }); return true; }
  catch { return false; }
}
// RIEN A L'ADRESSE LOCALE : LE HUB. Vecu : « Rien sur le port en question.
// je ne veux pas avoir a ouvrir le navigateur ». Une adresse locale muette
// passe par le hub (http://codelab-app-manager:9002/<projet>/) : le
// laissez-passer y demarre l'application et y connecte l'administrateur.
let parLeHub = false;
if (scenario.adresse) {
  const url = new URL(scenario.adresse);
  if (url.hostname === "localhost") url.hostname = "127.0.0.1";
  scenario.adresse = url.href;
  if (!(await repond(url))) {
    if (url.host === HUB_INTERNE)
      echouer(`le hub ne repond pas sur ${url.href} : codelab-app-manager tourne-t-il ?`);
    parLeHub = true;
    scenario.adresse = `http://${HUB_INTERNE}/${basename(dossier)}/`;
    dire(`rien sur ${url.href} : tournage par le hub, ${scenario.adresse}`);
  }
}
const taille = { width: scenario.taille?.largeur || 1600, height: scenario.taille?.hauteur || 900 };

// LE LAISSEZ-PASSER DE TOURNAGE. Vecu : « je ne veux pas avoir a me
// connecter ». Filmee par le hub (http://codelab-app-manager:9002/<app>/),
// une application privee reconnait l'administrateur sans formulaire : on
// presente au panneau la cle que le poste a recopiee (~/.codelab-tournage),
// il rend un ticket a usage unique pour CETTE application, que le
// navigateur echange contre un cookie de dix minutes avant de filmer. Voir
// « le laissez-passer de tournage » dans le proxy du panneau, et la regle
// 12 ter de SECURITE.md. Sans laissez-passer, le tournage continue : une
// application publique n'en a pas besoin.
const PANNEAU_INTERNE = process.env.CODELAB_PANNEAU_INTERNE || "http://codelab-app-manager:9001";
const FICHIER_CLE = process.env.CODELAB_TOURNAGE_FICHIER || join(homedir(), ".codelab-tournage");

// LE VRAI NOM. Vecu : « Prend le vrai nom de l'app avec les majuscules, pas
// le nom dans l'url ». Le modele de scenario met le nom du dossier
// (« wine-manager ») dans le titre, le carton de fin et la voix ; le panneau,
// lui, connait le nom affiche (« Wine Manager »). Seuls les noms techniques
// sont remplaces : un titre choisi a la main reste tel quel.
// L'ACCROCHE PAR DEFAUT. Le scenario automatique la laisse vide : la
// description de l'application au panneau (celle de sa tuile) la remplit.
// Une accroche ecrite a la main reste.
function prendreLaDescription(description) {
  if (!scenario.accroche && description) scenario.accroche = String(description).slice(0, 140);
}

function prendreLeVraiNom(titre, techniques) {
  if (!titre) return;
  const noms = [...new Set(techniques.filter(n => n && n !== titre))];
  if (!noms.length) return;
  const motif = new RegExp(`(^|[^\\w-])(${noms.map(n => n.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")).join("|")})(?![\\w-])`, "g");
  const remplacer = t => typeof t === "string" ? t.replace(motif, (_m, avant) => avant + titre) : t;
  const avant = scenario.titre;
  scenario.titre = noms.includes(scenario.titre) || !scenario.titre ? titre : remplacer(scenario.titre);
  if (scenario.fin) scenario.fin.titre = noms.includes(scenario.fin.titre) ? titre : remplacer(scenario.fin.titre);
  for (const e of scenario.etapes) e.voix = remplacer(e.voix);
  if (scenario.titre !== avant) dire(`titre : « ${scenario.titre} » (le nom de l'application au panneau).`);
}

async function demanderAuPanneau(chemin, corps) {
  const r = await fetch(`${PANNEAU_INTERNE}${chemin}`, {
    method: "POST",
    headers: { "X-CodeLab-Tournage": readFileSync(FICHIER_CLE, "utf-8").trim(),
               "Content-Type": "application/json" },
    body: JSON.stringify(corps || {}), signal: AbortSignal.timeout(60000),
  });
  const d = await r.json().catch(() => ({}));
  return r.ok && d.ticket ? d : { error: d.error || `HTTP ${r.status}` };
}

// Le ticket, d'abord par le DOSSIER du projet (vecu : « Application
// introuvable » -- l'application etait declaree sous un autre nom que son
// dossier), sinon par le nom ecrit dans l'adresse. L'adresse filmee devient
// celle que le panneau donne a l'application, le reste du chemin garde.
// 60 s d'attente : le panneau peut avoir a demarrer l'application.
async function demanderLaissezPasser(adresse) {
  if (!adresse) return null;
  const url = new URL(adresse);
  if (url.host !== HUB_INTERNE) {
    dire(`adresse locale (${url.host}) : pas de connexion CodeLab. Pour une application privee, ` +
         `filme-la par le hub (http://${HUB_INTERNE}/<app>/) : tu y seras connecte d'office.`);
    return null;
  }
  const [nom, ...reste] = url.pathname.split("/").filter(Boolean);
  if (!existsSync(FICHIER_CLE)) {
    dire(`pas de laissez-passer : ${FICHIER_CLE} absent (redemarre codelab-dev apres la mise a jour).`);
    return null;
  }
  try {
    let d = await demanderAuPanneau("/api/tournage", { dossier: dossier });
    if (d.error && nom) {
      const parNom = await demanderAuPanneau(`/api/tournage/${encodeURIComponent(nom)}`);
      d = parNom.error ? d : parNom;
    }
    if (d.error) { dire(`pas de laissez-passer : ${d.error}`); return null; }
    if (d.app !== nom) {
      url.pathname = `/${d.app}/` + (reste.length ? reste.join("/") + (url.pathname.endsWith("/") ? "/" : "") : "");
      scenario.adresse = url.href;
      dire(`application « ${d.app} » au panneau : tournage sur ${scenario.adresse}`);
    }
    if (d.demarree) dire("application demarree par le panneau pour le tournage.");
    prendreLeVraiNom(d.titre, [nom, d.app, basename(dossier)]);
    prendreLaDescription(d.description);
    return d.ticket;
  } catch (e) {
    dire(`pas de laissez-passer : le panneau ne repond pas (${e.message}).`);
    return null;
  }
}
const ticket = await demanderLaissezPasser(scenario.adresse);
if (parLeHub && !ticket)
  echouer(`l'application ne repond pas, et le hub ne la filme pas sans laissez-passer : ` +
          "demarre-la (panneau, ou un autre terminal), puis relance « codelab video ».");
const travail = mkdtempSync(join(tmpdir(), "codelab-video-"));
const sortie = join(dossier, "video");
mkdirSync(sortie, { recursive: true });

try {
  // ------------------------------ 1. la voix off ------------------------------
  // Synthetisee AVANT de filmer : chaque etape dure au moins le temps de sa
  // phrase, et le film suit donc la voix, pas l'inverse.
  const avecVoix = scenario.voix !== false && existsSync(VOIX)
    && spawnSync("piper", ["--help"], { stdio: "ignore" }).status === 0;
  if (scenario.voix !== false && !avecVoix) dire("pas de voix off : Piper ou la voix francaise est absent.");
  const voix = [];
  for (const [i, etape] of scenario.etapes.entries()) {
    if (!avecVoix || !etape.voix) { voix.push(null); continue; }
    const texte = join(travail, `voix-${i}.txt`), wav = join(travail, `voix-${i}.wav`);
    writeFileSync(texte, etape.voix);
    lancer("piper", ["-m", VOIX, "-i", texte, "-f", wav, "--sentence-silence", "0.25"]);
    voix.push({ wav, duree: duree(wav) });
  }

  const navigateur = await chromium.launch();

  // ------------------------------ 2. le tournage ------------------------------
  dire(`tournage de ${scenario.etapes.length} etape(s) sur ${scenario.adresse || "(adresse absente)"}...`);
  const contexte = await navigateur.newContext({
    viewport: taille, deviceScaleFactor: 1, locale: "fr-FR",
    baseURL: scenario.adresse, recordVideo: { dir: travail, size: taille },
  });
  // Le ticket s'echange HORS de toute page : rien n'apparait a l'image, et
  // le cookie rejoint ceux du contexte (contexte.request les partage).
  if (ticket) {
    const entree = new URL(scenario.adresse);
    entree.searchParams.set("codelab-tournage", ticket);
    const r = await contexte.request.get(entree.href, { maxRedirects: 0 });
    dire(r.status() === 302 ? "connecte par laissez-passer CodeLab (dix minutes)."
                            : `laissez-passer refuse (HTTP ${r.status()}).`);
    // Vecu : « des videos de presentation sans avoir a renseigner des
    // credentials ». Le laissez-passer donne l'identite signee de CodeLab ;
    // une application qui a son propre ecran de connexion l'ignore et
    // demande un mot de passe -- le film montrerait ce formulaire. Le
    // panneau ne peut pas la faire entrer a sa place sans connaitre ses
    // identifiants, donc sans les stocker : c'est l'application qui doit
    // accepter « Se connecter avec CodeLab » (section 9 du manuel). On
    // s'arrete AVANT de filmer, en le disant.
    const sonde = await contexte.request.get(scenario.adresse);
    if (formulaireDeConnexion(await sonde.text()))
      echouer(`« ${scenario.titre || scenario.adresse} » affiche son propre formulaire de connexion `
        + "malgre le laissez-passer : elle n'accepte pas encore « Se connecter avec CodeLab ». "
        + "Branche codelab_auth (section 9 du AGENTS.md du projet : connexion silencieuse), puis relance "
        + "codelab video. Aucun mot de passe a mettre dans le scenario.");
  }
  // Un curseur VISIBLE : un navigateur sans ecran n'en dessine pas, et une
  // demonstration ou les clics viennent de nulle part se suit mal.
  await contexte.addInitScript(() => {
    addEventListener("DOMContentLoaded", () => {
      const c = document.createElement("div");
      c.style.cssText = "position:fixed;z-index:2147483647;left:0;top:0;width:22px;height:22px;" +
        "margin:-11px 0 0 -11px;border-radius:50%;background:rgba(20,20,20,.35);" +
        "border:2px solid #fff;box-shadow:0 1px 6px rgba(0,0,0,.35);pointer-events:none;" +
        "transition:transform .12s;transform:translate(-100px,-100px)";
      document.documentElement.appendChild(c);
      addEventListener("mousemove", e => { c.style.transform = `translate(${e.clientX}px,${e.clientY}px)`; }, true);
      addEventListener("mousedown", () => { c.style.background = "rgba(20,20,20,.6)"; }, true);
      addEventListener("mouseup", () => { c.style.background = "rgba(20,20,20,.35)"; }, true);
    });
  });
  // LE FILM COMMENCE SUR LA PAGE CHARGEE. L'enregistrement part a la
  // creation de la page, sur une page blanche : le titre se terminerait sur
  // une fenetre vide. On charge l'adresse d'abord, et le montage coupe tout
  // ce qui precede (coupe, en secondes).
  const naissance = Date.now();
  const page = await contexte.newPage();
  if (scenario.adresse) {
    await page.goto(scenario.adresse, { waitUntil: "load" }).catch(() => {});
    await attendre(0.5);
  }
  const debutFilm = Date.now();
  const coupe = (debutFilm - naissance) / 1000;
  const outils = {
    page,
    pause: attendre,
    // Le curseur glisse jusqu'a l'element, puis clique.
    cliquer: async (selecteur) => {
      const cible = page.locator(selecteur).first();
      await cible.scrollIntoViewIfNeeded();
      const b = await cible.boundingBox();
      if (b) await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2, { steps: 28 });
      await attendre(0.15);
      await cible.click();
    },
    // Frappe lettre a lettre, comme quelqu'un.
    taper: async (selecteur, texte) => {
      await outils.cliquer(selecteur);
      await page.keyboard.type(String(texte), { delay: 55 });
    },
    // Defilement doux, en pixels (negatif : vers le haut).
    defiler: async (pixels) => {
      const pas = Math.max(1, Math.round(Math.abs(pixels) / 40));
      for (let i = 0; i < pas; i++) { await page.mouse.wheel(0, Math.sign(pixels) * 40); await attendre(0.016); }
    },
    survoler: async (selecteur) => {
      const b = await page.locator(selecteur).first().boundingBox();
      if (b) await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2, { steps: 28 });
    },
    // LE TOUR AUTOMATIQUE (le scenario modele). Vecu : « que chaque
    // application puisse creer une video facilement » -- sans scenario a
    // ecrire, la video montre quand meme l'application. On parcourt la
    // page d'un ecran a l'autre, puis on remonte ; une page qui tient sur
    // un ecran voit le curseur passer sur ses liens et boutons. JAMAIS de
    // clic : un tour automatique ne doit rien creer, rien supprimer.
    visiter: async ({ ecrans = 5, pause = 1.4 } = {}) => {
      await attendre(pause);
      const hauteur = await page.evaluate(() => Math.max(document.documentElement.scrollHeight,
        document.body ? document.body.scrollHeight : 0));
      const pas = Math.round(taille.height * 0.7);
      const n = Math.min(ecrans, Math.ceil(Math.max(0, hauteur - taille.height) / pas));
      if (n > 0) {
        for (let i = 0; i < n; i++) { await outils.defiler(pas); await attendre(pause); }
        await outils.defiler(-pas * n);
        await attendre(pause * 0.7);
        return;
      }
      const cibles = await page.locator("a:visible, button:visible, [role=button]:visible").all();
      for (const c of cibles.slice(0, 4)) {
        const b = await c.boundingBox().catch(() => null);
        if (!b || b.y > taille.height || b.x > taille.width) continue;
        await page.mouse.move(b.x + b.width / 2, b.y + b.height / 2, { steps: 32 });
        await attendre(pause * 0.8);
      }
    },
  };
  const reperes = [];
  for (const [i, etape] of scenario.etapes.entries()) {
    const debut = (Date.now() - debutFilm) / 1000;
    reperes.push(debut);
    try {
      if (etape.geste) await etape.geste(outils);
    } catch (e) {
      throw new Error(`etape ${i + 1} : ${e.message.split("\n")[0]}`);
    }
    const voulu = Math.max(etape.duree || 0, voix[i] ? voix[i].duree + 0.5 : 0, 1.5);
    await attendre(voulu - ((Date.now() - debutFilm) / 1000 - debut));
  }
  await attendre(0.6);
  const filmBrut = await page.video().path();
  await contexte.close();
  await navigateur.close();

  // ------------------------------ 3. l'habillage ------------------------------
  // Le titre et la fin, dessines image par image ; pour la demonstration,
  // des images fixes (fond, cadre, masque, sous-titres) que ffmpeg compose.
  // Voir habillage.mjs.
  dire("habillage (titre anime, fenetre, sous-titres, musique)...");
  const dureeDemo = Math.max(1, duree(filmBrut) - coupe);
  const o = preparer({ scenario, adresse: scenario.adresse, dossierOutils: OUTILS });
  const image = (t, nom) => {
    const png = join(travail, nom);
    lancer("ffmpeg", ["-y", "-loglevel", "error", "-ss", String(Math.max(0, t)), "-i", filmBrut,
                      "-frames:v", "1", "-vf", `scale=${o.f.w}:${o.f.h}`, png]);
    return png;
  };
  const premiere = image(coupe + 0.05, "premiere.png");
  const derniere = image(coupe + dureeDemo - 0.2, "derniere.png");
  const habits = await (async () => {
    const nav = await chromium.launch();
    try {
      const fixes = await pieces(nav, o, travail);
      // Un sous-titre par etape qui parle : de son debut au debut de la
      // suivante. La video se comprend aussi sans le son.
      const phrases = scenario.etapes.map(e => (typeof e.voix === "string" ? e.voix.trim() : ""));
      const sous = await sousTitres(nav, o, phrases, travail);
      const films = await titreEtFin(nav, o, { premiere, derniere, dureeDemo, dossier: travail });
      return { ...fixes, sous, ...films };
    } finally {
      await nav.close();
    }
  })();

  // ------------------------------ 4. le montage ------------------------------
  dire("montage...");
  const total = DUREE_INTRO + dureeDemo + DUREE_FIN;
  const entrees = ["-i", habits.intro, "-i", filmBrut, "-i", habits.fin];
  const fixe = f => ["-loop", "1", "-framerate", String(IPS), "-t", String(dureeDemo), "-i", f];
  entrees.push(...fixe(habits.fond), ...fixe(habits.cadre), ...fixe(habits.masque));
  const n = () => entrees.filter(x => x === "-i").length - 1;
  const filtres = [
    `[1:v]trim=start=${coupe},setpts=PTS-STARTPTS,fps=${IPS},scale=${o.f.w}:${o.f.h},format=yuva420p[film]`,
    `[5:v]format=gray,scale=${o.f.w}:${o.f.h}[coins]`,
    "[film][coins]alphamerge[contenu]",
    `[3:v]crop=1920:1080:${POS_FOND_FFMPEG},format=yuva420p[fond]`,
    "[fond][4:v]overlay=0:0[cadre]",
    `[cadre][contenu]overlay=${o.f.x}:${o.f.contenuY}:eof_action=repeat[d0]`,
  ];
  let courant = "d0";
  habits.sous.forEach((png, i) => {
    if (!png) return;
    const a = reperes[i] + 0.1;
    const b = Math.max(a + 0.6, (i + 1 < reperes.length ? reperes[i + 1] : dureeDemo) - 0.1);
    entrees.push(...fixe(png));
    filtres.push(`[${n()}:v]format=yuva420p,fade=t=in:st=${a}:d=0.25:alpha=1,` +
                 `fade=t=out:st=${b - 0.25}:d=0.25:alpha=1[s${i}]`,
                 `[${courant}][s${i}]overlay=0:0[d${i + 1}]`);
    courant = `d${i + 1}`;
  });
  filtres.push(`[${courant}]trim=duration=${dureeDemo},format=yuv420p,setsar=1[demo]`,
               "[0:v]format=yuv420p,setsar=1[intro]", "[2:v]format=yuv420p,setsar=1[fin]",
               "[intro][demo][fin]concat=n=3:v=1:a=0[v]");
  // Les voix, chacune a l'instant ou son etape commence (apres le titre).
  const pistes = [];
  voix.forEach((v, i) => {
    if (!v) return;
    entrees.push("-i", v.wav);
    const ms = Math.round((DUREE_INTRO + reperes[i] + 0.2) * 1000);
    filtres.push(`[${n()}:a]aresample=48000,adelay=${ms}|${ms},aformat=channel_layouts=stereo[a${i}]`);
    pistes.push(`[a${i}]`);
  });
  if (pistes.length) filtres.push(`${pistes.join("")}amix=inputs=${pistes.length}:normalize=0,` +
                                  `apad,atrim=0:${total}[voix]`);
  // La musique : celle du projet (video/musique.mp3), sinon composee pour
  // cette video ; « musique: false » dans le scenario, aucune. Sous la voix,
  // elle s'efface d'elle-meme (sidechaincompress) et revient entre les
  // phrases.
  const musiqueProjet = join(sortie, "musique.mp3");
  let musique = null;
  if (scenario.musique !== false) {
    if (existsSync(musiqueProjet)) {
      entrees.push("-stream_loop", "-1", "-i", musiqueProjet);
    } else {
      entrees.push("-i", composer(join(travail, "musique.wav"), total));
    }
    filtres.push(`[${n()}:a]aresample=48000,aformat=channel_layouts=stereo,volume=${pistes.length ? 0.55 : 0.85},` +
                 `atrim=0:${total},afade=t=out:st=${Math.max(0, total - 2)}:d=2[mus]`);
    musique = "[mus]";
  }
  let son = null;
  if (pistes.length && musique) {
    filtres.push("[voix]asplit=2[voix1][voix2]",
                 "[mus][voix2]sidechaincompress=threshold=0.04:ratio=6:attack=20:release=450[musbas]",
                 "[voix1][musbas]amix=inputs=2:normalize=0[a]");
    son = "[a]";
  } else if (pistes.length || musique) {
    filtres.push(`${pistes.length ? "[voix]" : musique}anull[a]`);
    son = "[a]";
  }
  const sansSon = !son;
  const fichierMp4 = join(travail, "presentation.mp4");
  // DEUX FILS, PAS UN PAR COEUR. Vecu : « ffmpeg a echoue : », sans un mot.
  // ffmpeg compte les coeurs de l'HOTE, pas les 1,5 CPU du conteneur, et
  // x264 garde des images en memoire pour chaque fil : mesure sur ce
  // montage, 391 Mo a 2 fils, 687 Mo a 16, 998 Mo a 32. Sur un gros
  // serveur, il depassait le mem_limit de codelab-dev (1280 Mo a l'epoque) et
  // le noyau le tuait. Deux fils suffisent a 1,5 CPU : rien de plus lent.
  lancer("ffmpeg", ["-y", "-loglevel", "error", "-filter_complex_threads", "2", ...entrees,
    "-filter_complex", filtres.join(";"), "-map", "[v]", ...(sansSon ? [] : ["-map", son]),
    "-c:v", "libx264", "-preset", "veryfast", "-crf", "20", "-pix_fmt", "yuv420p", "-threads", "2",
    ...(sansSon ? [] : ["-c:a", "aac", "-b:a", "192k"]),
    "-movflags", "+faststart", "-t", String(total), fichierMp4]);
  // L'affiche : une image de la demonstration, pas le titre.
  const fichierJpg = join(travail, "affiche.jpg");
  lancer("ffmpeg", ["-y", "-loglevel", "error", "-ss", String(DUREE_INTRO + Math.min(2, dureeDemo / 2)),
                    "-i", fichierMp4, "-frames:v", "1", "-q:v", "3", fichierJpg]);
  // En dernier, et d'un coup : le hub ne voit jamais une video a moitie
  // ecrite. Copie a cote, puis renommage (le dossier temporaire peut etre
  // sur un autre disque que le projet).
  for (const [source, nom] of [[fichierJpg, "affiche.jpg"], [fichierMp4, "presentation.mp4"]]) {
    copyFileSync(source, join(sortie, `.${nom}.tmp`));
    renameSync(join(sortie, `.${nom}.tmp`), join(sortie, nom));
  }
  dire(`video/presentation.mp4 prete (${Math.round(total)} s${sansSon ? ", sans son" : ""}) :` +
       " elle apparait dans le hub, sur la tuile de l'application.");
} catch (e) {
  echouer(e.message);
} finally {
  rmSync(travail, { recursive: true, force: true });
}
