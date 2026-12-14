# Notchord

Contrôlez le média en cours de lecture depuis l’encoche de votre Mac. La pochette et les quatre barres restent visibles pendant la lecture. Survolez l’encoche pour afficher le titre, la progression et les commandes.

<p align="center">
  <img src="docs/compact.png" alt="Notchord en mode compact avec la pochette à gauche et les barres à droite" width="424">
  <br>
  <img src="docs/deploye.png" alt="Panneau ouvert avec les commandes de lecture et la barre de progression" width="424">
</p>

Notchord suit le lecteur actif indiqué par macOS. Selon le lecteur, il peut s’agir d’une application de musique, d’un onglet de navigateur ou d’une vidéo. Sur un écran sans encoche, le panneau apparaît au centre de la barre des menus.

## Installer depuis les sources

Utilisez un Mac sous macOS 14 ou version ultérieure avec Xcode et Swift 6. Les commandes suivantes s’exécutent à la racine du dépôt.

```bash
./scripts/install.sh
```

Le script construit et signe l’application, l’installe dans `/Applications` et la lance. Il utilise un certificat Apple Development s’il en trouve un dans le trousseau. Sinon, il applique une signature ad hoc. Pour imposer cette dernière, lancez `NOTCHORD_SIGN_IDENTITY=- ./scripts/install.sh`.

Pour construire uniquement `dist/Notchord.app`, utilisez `./scripts/build-app.sh`. Le bundle contient le pont de lecture, les polices et les icônes nécessaires au fonctionnement de l’application.

## Utilisation

| Geste | Résultat |
| --- | --- |
| Survoler l’encoche pendant 0,15 s | Ouvrir les commandes |
| Cliquer ou glisser sur la barre | Se déplacer dans une piste de durée connue |
| Cliquer sur la pochette | Ouvrir l’application source |
| Faire un clic droit sur l’encoche | Activer le lancement à la connexion ou quitter Notchord |
| Rouvrir Notchord depuis le Finder ou Spotlight | Afficher ce même menu quand l’encoche est masquée |

Le panneau se replie lorsque le pointeur le quitte. Un média en pause reste visible deux minutes. Les barres indiquent l’état de lecture sans analyser le son. En mode compact, chaque côté de la pochette et de l’égaliseur dispose de 6,5 points de marge. Sur une barre des menus très chargée, l’encoche peut recouvrir une icône voisine.

## Confidentialité et limites

L’application traite les données de lecture sur le Mac. Elle ne conserve aucun historique et ne télécharge pas de pochette. Quand le lecteur ne transmet pas d’image, une note de musique la remplace. Une session WebKit privée peut apparaître sous le nom « Média sans titre ».

Notchord dépend de MediaRemote, un framework privé de macOS. Le pont Objective-C est chargé dans le processus système `/usr/bin/perl`. Il échange avec l’application par deux tubes locaux. Une mise à jour de macOS peut rendre cette intégration indisponible. Le menu indique si le pont manque ou si des symboles requis sont absents.

Les commandes disponibles dépendent du lecteur. Notchord vérifie le processus actif avant d’envoyer la commande. Si la source change entre l’affichage et le clic, le pont peut ignorer le clic. Certains lecteurs web indiquent une pause alors que la position avance. Notchord compare les positions annoncées pour le même morceau et le même processus. Sans confirmation pendant deux secondes, il revient à l’état de pause.

## Tester

```bash
./scripts/test.sh
```

Cette commande teste le pont Objective-C avec un lecteur simulé, puis lance les tests Swift du modèle, des gestes et des commandes. Elle ne pilote pas votre lecteur actif.

Pour filmer les animations, quittez Notchord puis lancez la commande suivante. Elle enregistre aussi la zone du bureau autour du panneau. Vérifiez le contenu de la vidéo avant tout partage.

```bash
NOTCHORD_CAPTURE=/tmp/notchord.mov swift test --filter NotchAnimationCapture
```

Le [lecteur factice](scripts/fake-player.swift) publie des pistes silencieuses auprès de macOS. Ses options permettent de simuler une pochette volumineuse, une source intermittente ou de fausses pauses.

## Code et licences

- [NotchordCore](Sources/NotchordCore) contient les états du panneau, le décodage des messages et la détection de lecture.
- [Notchord](Sources/Notchord) contient les vues SwiftUI, la fenêtre AppKit et le lancement du pont.
- [NowPlayingBridge](Sources/NowPlayingBridge/bridge.m) reçoit les notifications et transmet les commandes.

Le code original est publié sous [licence MIT](LICENSE). Les ressources intégrées conservent leurs licences respectives.

| Ressource | Licence |
| --- | --- |
| Libre Franklin | [SIL Open Font License 1.1](Support/Licenses/LibreFranklin-OFL.txt) |
| Hubot Sans | [SIL Open Font License 1.1](Support/Licenses/HubotSans-OFL.txt) |
| Phosphor Icons | [MIT](Support/Licenses/Phosphor-MIT.txt) |
