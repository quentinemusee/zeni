# Cahier des charges – App de budget partagé

Dec 10, 2026 · @Quentin

## Vision et périmètre

Zeni est une application Android de suivi de budget, utilisable seul ou à plusieurs, qui synchronise automatiquement les comptes bancaires et aide à tenir des objectifs mensuels communs et personnels.

**Utilisateurs de la V1 :** deux personnes, sur Google Pixel 10a et Pixel 11 Pro. Banques : Boursorama (compte commun et comptes perso), Crédit Agricole, BNP Paribas.

**Ambition :** pouvoir devenir un produit. Le code est donc écrit dès la V1 pour plusieurs utilisateurs, plusieurs espaces partagés, plusieurs langues et plusieurs fournisseurs bancaires, sans les exploiter tous.

### Principes

- **Solo d'abord.** L'app est complète pour une personne seule ; le partage est une fonctionnalité qu'on active.
- **Confidentialité par défaut.** Un compte perso est caché tant que son propriétaire ne décide pas de le montrer. La base de données applique ces règles, pas seulement l'interface.
- **Accord unanime pour tout ce qui est partagé.** Une vue combinée ou une répartition des contributions n'est active que si tous les membres concernés l'acceptent ; chacun peut retirer son accord, ou donner une autorisation globale pour ne plus avoir à confirmer.
- **L'épargne n'est jamais du budget.** Livrets, assurance-vie, PEA… comptent dans le patrimoine, jamais dans l'argent disponible du mois.
- **Simple à l'écran, souple en dessous.** Les objectifs se combinent librement, mais chaque écran n'en montre que ce qui sert.
- **Design épuré** : Material 3, une couleur d'accent, beaucoup d'espace, des chiffres lisibles d'un coup d'œil.

## Utilisateurs, espaces et visibilité

Chaque utilisateur a un espace personnel ; un espace partagé réunit N membres autour de comptes communs et de budgets communs.

### Comptes utilisateur

- Connexion avec Google uniquement en V1 (Supabase Auth, fournisseur Google, via Credential Manager d'Android). D'autres méthodes viendront plus tard.
- Profil : nom affiché, avatar, langue, revenus mensuels déclarés (facultatifs, utilisés pour la répartition des contributions).

### Espaces partagés

- Un utilisateur crée un espace partagé et invite d'autres membres par lien ou QR code.
- Un compte bancaire appartient soit à une personne (compte perso), soit à un espace partagé (compte commun). Le compte commun est visible en détail par tous les membres de l'espace.
- Les budgets et objectifs existent dans l'espace personnel ou dans un espace partagé.
- Un membre peut quitter l'espace ; ses comptes perso cessent alors immédiatement d'être visibles par les autres.

### Visibilité des comptes perso

Chaque propriétaire choisit, compte par compte et espace par espace, ce que les autres membres voient. Valeur par défaut : caché.

| Niveau | Ce que voient les autres membres |
| --- | --- |
| Caché (défaut) | Rien : le compte n'existe pas pour eux |
| Solde seul | Nom du compte, banque, solde, avancement des objectifs perso liés |
| Détail complet | Tout, y compris les transactions |

**Les totaux s'affichent toujours sous le simple libellé « Total »**, sans badge ni mention de compte masqué. Chacun voit donc le total de ce qui lui est visible, et personne ne peut déduire qu'un autre membre cache un compte.

### Vue combinée (commun + perso)

- Par défaut, les budgets communs et perso s'affichent séparément.
- La vue combinée s'active dans un espace partagé seulement quand **tous** les membres l'ont acceptée. Chacun peut retirer son accord à tout moment ; la vue redevient séparée pour tout le monde, immédiatement.
- Même en vue combinée, un compte perso caché reste caché : la vue combinée n'additionne que ce que chacun a rendu visible.

### Transactions perso marquées « commune »

Une dépense perso marquée comme commune (voir la section Dépenses communes) devient visible par les membres de l'espace, elle seule, même si son compte est caché. L'interface le dit au moment du marquage : « Cette dépense sera visible par les membres de \<espace> ».

### Accords entre membres et autorisation globale

Tout réglage partagé qui demande l'accord de tous (vue combinée, répartition des contributions, mode des dépenses communes, budgets et provisions communs, règles de catégorisation de l'espace) passe par une demande que chaque membre accepte ou refuse.

- Chaque membre peut **donner son autorisation pour tout** dans un espace partagé : les changements proposés par les autres membres s'appliquent alors immédiatement, sans attendre sa confirmation.
- Si tous les membres sauf l'auteur du changement ont donné cette autorisation, le changement s'applique dès qu'il est fait.
- Le membre est quand même prévenu par une notification (« Léa a modifié un budget ») ; il retrouve le détail (400 € → 450 €) dans l'historique de l'espace et peut y annuler le changement.
- L'autorisation est désactivée par défaut et se retire à tout moment.
- Elle ne couvre jamais ce qui appartient à une seule personne : la visibilité de ses comptes perso, son revenu déclaré, ses catégories personnelles. Seul leur propriétaire les change.

## Comptes et synchronisation bancaire

La V1 synchronise les comptes via l'API Enable Banking, en mode restreint gratuit, derrière une interface interne qui permet de changer de fournisseur sans toucher au reste du code.

### Enable Banking en mode restreint

- Gratuit, mais limité aux comptes liés à l'application dans le portail Enable Banking ([doc Enable Banking](https://enablebanking.com/docs/api/linked-accounts/)). Les deux utilisateurs lient leurs comptes via l'application enregistrée par le développeur.
- Pour un produit ouvert au public, il faudra un contrat : la tarification de production se fait sur devis.
- Les appels se font **uniquement côté serveur** (Supabase Edge Functions) : l'API exige une signature JWT avec une clé privée qui ne doit jamais être dans l'app.

### Interface `BankDataProvider`

Une interface côté serveur, implémentée par `EnableBankingProvider` en V1 :

- `listInstitutions(country)`
- `startAuthorization(institution, redirectUrl)` → URL de consentement
- `completeAuthorization(code)` → session et comptes
- `fetchBalances(account)` et `fetchTransactions(account, since)`
- `consentExpiry(session)`

Les données reçues sont converties en modèle interne (montant en centimes, devise, date d'opération, date de valeur, libellé brut, identifiant bancaire) avant d'être stockées. Aucun type du fournisseur ne sort de l'adaptateur.

### Connecter soi-même les banques (option produit)

Techniquement faisable, mais réglementé : interroger les API DSP2 des banques pour le compte de tiers suppose d'être enregistré auprès de l'ACPR comme prestataire de services d'information sur les comptes (PSIC), avec une assurance responsabilité civile professionnelle et des certificats eIDAS (QWAC) ([ACPR, enregistrement PSIC](https://acpr.banque-france.fr/sites/default/files/media/2024/11/20/20241120_instruction_2019-i-22.pdf)). Il faut aussi intégrer chaque banque une par une (norme STET en France). C'est une décision à prendre le jour où le produit existe ; l'interface `BankDataProvider` rend ce changement possible sans réécrire l'app.

### Types de comptes

| Type | Exemples | Compte dans le budget | Compte dans le patrimoine |
| --- | --- | --- | --- |
| Courant | Compte commun, comptes perso | Oui | Oui |
| Épargne | Livret A, LDDS, LEP, livrets | Non | Oui |
| Placement | Assurance-vie, PEA, compte-titres, PER | Non | Oui |

La DSP2 couvre les comptes de paiement : les livrets et surtout les placements ne seront probablement pas tous récupérables par l'API. L'app permet donc de créer un **compte manuel** (solde saisi à la main, avec la date de mise à jour affichée) pour tout ce que la synchronisation ne couvre pas. À vérifier banque par banque pendant le jalon 2.

Un virement d'un compte courant vers un compte d'épargne n'est pas une dépense : il est classé « Épargne » et alimente l'objectif d'épargne du mois.

### Synchronisation

- Une synchronisation automatique par jour (tâche planifiée `pg_cron` qui appelle une Edge Function), plus une synchronisation à la demande en tirant l'écran vers le bas. La DSP2 limite les accès sans l'utilisateur à quatre par jour et par compte.
- Dédoublonnage par identifiant bancaire, sinon par empreinte (compte, date, montant, libellé).
- Les transactions « en attente » sont affichées comme telles puis remplacées par la version comptabilisée.
- Historique récupéré au premier lien : le maximum que la banque accepte.

### Importer le fichier d'une banque

Le site d'une banque remonte plus loin que la synchronisation, et marche encore quand elle s'arrête. Dans les options d'un compte, « Importer un fichier » ajoute les opérations d'un fichier CSV, que le compte soit lié à une banque ou tenu à la main.

- **Depuis le navigateur** : le fichier que le site de la banque vient de donner s'ouvre avec Zeni, ou se partage avec lui. Zeni demande « Dans quel compte ? » et propose d'abord celui qui a déjà le plus d'opérations du fichier. Un compte que Zeni ne connaît pas encore se crée au passage.
- **Aucun réglage** : Zeni trouve seul les colonnes, le format des dates et des montants. S'il lui manque une réponse, il ne pose que celle-là (« Quelle colonne contient les montants ? »). « Comment Zeni lit ce fichier » permet de le corriger.
- **Rien en double** : ce que le compte connaît déjà est reconnu, même daté à quelques jours près ou écrit autrement. La page montre le nouveau, le déjà connu et les lignes ignorées, avec leur raison ; un appui sur une ligne change son sort.
- **Le solde** : celui du fichier s'il est plus récent, sinon celui du compte avec les nouvelles opérations, ou un montant saisi. Il se voit avant d'ajouter.
- **Sans risque** : « Annuler » reprend tout ; ensuite, les options du compte permettent de retirer le dernier fichier importé.
- **La banque a le dernier mot** : quand elle donne à son tour une opération importée, elle la remplace, en gardant sa catégorie.

Le fichier reste sur le téléphone : seules ses opérations partent vers le serveur.

### Expiration du consentement

Chaque lien bancaire expire (environ 180 jours, selon la banque). L'app affiche la date d'expiration sur chaque compte et envoie un rappel chaque jour pendant les 7 jours qui la précèdent, avec un bouton « Reconnecter » qui relance le parcours de consentement.

## Budgets, objectifs et provisions

Trois sortes d'objectifs se combinent librement dans chaque espace, et les dépenses annuelles sont lissées en provisions mensuelles.

### Le mois budgétaire

Par défaut du 1er au dernier jour du mois. Chaque espace peut choisir un autre jour de début (par exemple le 25, jour de paie).

### Les trois sortes d'objectifs

| Sorte | Règle | Exemple | Affichage |
| --- | --- | --- | --- |
| Budget de catégorie | Plafond de dépenses par mois, sur une catégorie ou sous-catégorie | Courses : 400 € | Barre qui se remplit, verte puis orange puis rouge |
| Objectif d'épargne | Montant minimal à mettre de côté dans le mois | 800 € par mois | Barre qui se remplit vers la cible |
| Projet à date | Montant cible à une date ; l'app calcule l'effort mensuel restant | Voyage : 3 000 € en août | Montant mis de côté, mensualité conseillée, date |

- Un même espace peut avoir des budgets, un objectif d'épargne et plusieurs projets en même temps.
- Un projet peut être rattaché à un compte d'épargne : son avancement suit alors le solde du compte.
- Les budgets se reconduisent d'un mois sur l'autre ; un budget modifié ne change que le mois en cours et les suivants.
- Option par budget : report du reste non dépensé (ou du dépassement) sur le mois suivant. Désactivée par défaut.
- Les catégories sans budget comptent dans le total du mois sans plafond.

L'écran de création commence par une question — « Que voulez-vous faire ? Limiter une dépense / Épargner chaque mois / Préparer un projet » — au lieu d'exposer les trois modèles en même temps.

### Provisions pour dépenses annuelles

Une provision transforme une dépense ponctuelle (assurance, taxe foncière, cadeaux de Noël) en charge mensuelle, sans la compter deux fois.

- **Définition :** nom, montant, catégorie, échéance(s) (une ou plusieurs dates par an), espace (perso ou commun), règle de rapprochement (libellé contenant…, montant approximatif).
- **Chaque mois :** la part mensuelle (montant restant ÷ mois restants avant l'échéance) apparaît comme une dépense prévue dans le budget du mois et s'ajoute au montant réservé.
- **À l'échéance :** la vraie transaction est rattachée à la provision, automatiquement par la règle ou à la main. Elle consomme le montant réservé et ne compte pas une seconde fois dans le budget du mois.
- **Provision créée tard :** la part mensuelle est recalculée sur les mois restants ; si la dépense tombe avant que la réserve soit complète, le manque s'affiche en clair.
- **Montant réel différent :** l'écart est affiché et l'app propose d'ajuster le montant de l'année suivante.

### L'en-tête de solde

Au centre de l'accueil de chaque espace, le **Disponible** ; un appui dessus montre le calcul :

- **Solde** : somme des comptes courants visibles (le « Total »).
- **Réservé** : montant accumulé des provisions non encore dépensées.
- **Disponible** = Solde − Réservé − dépenses prévues d'ici la fin du mois (prélèvements récurrents détectés).

L'épargne et les placements s'affichent à part, dans le Patrimoine de l'onglet Comptes.

## Catégories et catégorisation

Les catégories ont deux niveaux, se personnalisent librement, et chaque correction de l'utilisateur devient une règle réutilisée pour les transactions suivantes.

### Catégories

- Deux niveaux : catégorie et sous-catégorie (Logement > Loyer, Alimentation > Restaurants).
- Une liste par défaut, traduite en français et en anglais, est fournie à la création du compte. Elle reste modifiable : renommer, masquer, réordonner.
- Chacun peut créer ses catégories et sous-catégories, avec une icône (bibliothèque Material Symbols) et une couleur facultatives.
- Catégories spéciales non modifiables : Revenus, Épargne, Virement interne, Non catégorisé. Un virement entre deux comptes connus est détecté et classé « Virement interne » : il ne compte ni en dépense ni en revenu.

### Portée et partage

| Portée | Créée dans | Utilisable par |
| --- | --- | --- |
| Par défaut | Fournie par l'app | Tout le monde |
| Personnelle | L'espace perso | Son créateur |
| Partagée | Un espace partagé | Tous les membres, sur les transactions de cet espace |

- Quand un membre catégorise une opération du compte commun, la liste montre les catégories partagées de l'espace, avec le nom de leur créateur (« créée par Léa »).
- Un membre peut copier une catégorie partagée dans ses catégories personnelles en un geste (« Ajouter à mes catégories »). La copie est indépendante de l'originale.

### Catégorisation automatique

Ordre d'application à chaque nouvelle transaction :

1. **Règle de l'utilisateur ou de l'espace** : libellé normalisé déjà catégorisé à la main, ou règle explicite (libellé contient « CARREFOUR » → Courses).
2. **Règles par défaut** fournies avec l'app (enseignes courantes en France).
3. Sinon « Non catégorisé », avec un compteur sur l'accueil pour inviter à trier.

- **Normalisation du libellé** avant comparaison : majuscules, suppression des dates, numéros de carte, références et villes (« CB CARREFOUR 12/03 PARIS 15 » → « CARREFOUR »).
- **Apprentissage** : corriger une catégorie crée ou met à jour la règle pour ce libellé normalisé, et propose d'appliquer la correction aux transactions passées identiques.
- Les règles de l'espace partagé s'appliquent aux comptes communs ; les règles perso aux comptes perso.
- Une transaction peut être découpée en plusieurs catégories (par exemple un ticket d'hypermarché : 80 € de courses, 40 € de maison).

## Dépenses communes et contributions

Une dépense commune payée avec un compte perso compte dans le budget commun et crée une dette entre membres ; les virements vers le compte commun suivent une répartition que tous les membres ont acceptée.

### Dépense commune payée avec un compte perso

Réglage de l'espace partagé, choisi d'un commun accord :

| Mode | Effet | Par défaut |
| --- | --- | --- |
| Commune + équilibre | Compte dans le budget commun ; l'app calcule qui doit combien à qui | Oui |
| Commune sans équilibre | Compte dans le budget commun, sans dette | Non |
| Ignorer | Seuls les comptes communs alimentent le budget commun | Non |

- Marquage depuis le détail d'une transaction perso : « Dépense commune », avec répartition par défaut de l'espace (50/50, au prorata, ou montants libres).
- La transaction compte alors dans le budget commun et sort du budget perso.
- Un règlement (virement entre membres, ou remboursement depuis le compte commun) se rapproche de la dette et la solde. On peut aussi solder à la main.
- L'écran « Équilibre » montre le solde net entre membres et la liste des dépenses qui le composent, en simplifiant les dettes croisées quand il y a plus de deux membres.

### Contributions au compte commun

- Chaque membre déclare son revenu mensuel (facultatif, visible des autres membres seulement s'il l'accepte).
- L'app propose une répartition : égale, ou au prorata des revenus. Exemple : 2 400 € et 1 600 € de revenus, 1 000 € de besoin commun → 600 € et 400 €.
- Le besoin commun mensuel est calculé à partir des budgets communs + provisions communes + dépenses régulières sans budget (abonnements, factures) + objectif d'épargne commun, et peut être saisi à la main. Ce que le groupe verse déjà chaque mois est aussi proposé.
- Les membres peuvent modifier la proposition. Une répartition n'entre en vigueur que lorsque tous l'ont acceptée ou ont donné leur autorisation globale ; une modification relance l'accord.
- Une nouvelle répartition commence ce mois-ci si le jour prévu n'est pas passé, sinon le mois suivant.
- Les virements mensuels vers le compte commun sont reconnus automatiquement et cochent la contribution du mois. Un virement supplémentaire est enregistré comme contribution exceptionnelle. Si plusieurs membres peuvent l'avoir envoyé, l'app demande de qui il vient, et s'en souvient.
- Un rappel est envoyé si la contribution du mois n'est pas arrivée deux jours ouvrés après la date prévue, au membre concerné seulement. Un compte que la banque ne lit pas n'est en retard que d'après les opérations saisies.

## Alertes et notifications

Les alertes de budget sont des seuils en pourcentage, aussi nombreux que voulu ; deux sont créés par défaut, à 80 % et 100 %.

### Alertes de budget

- Chaque budget (de catégorie ou total du mois) porte une liste de seuils en pourcentage, de 1 % à 999 %.
- À la création du compte, un modèle par défaut contient deux seuils : 80 % et 100 %. Il s'applique à chaque nouveau budget et reste modifiable dans les paramètres (ajouter, retirer, changer).
- Chaque budget peut garder le modèle ou avoir ses propres seuils.
- Une alerte part une seule fois par seuil et par mois, au moment de la synchronisation qui fait franchir le seuil. Si une synchronisation en franchit plusieurs, seul le plus haut est annoncé.
- Dans un espace partagé, chaque membre choisit s'il reçoit les alertes des budgets communs.

### Autres notifications

| Notification | Déclencheur | Par défaut |
| --- | --- | --- |
| Reconnexion bancaire | Chaque jour pendant les 7 jours avant l'expiration du consentement | Activée |
| Demande d'accord | Un membre propose un changement de réglage partagé | Activée |
| Changement appliqué | Un changement s'applique grâce à l'autorisation globale | Activée |
| Contribution manquante | Le virement vers le compte commun n'est pas arrivé à la date prévue | Activée |
| Récap mensuel | Le premier matin du mois budgétaire suivant, si de l'argent est entré ou sorti | Activée |
| Grosse dépense | Transaction au-dessus d'un montant choisi | Désactivée |
| Nouvel abonnement détecté | Un prélèvement récurrent apparaît | Activée |

Les notifications restent consultables dans l'app pendant 90 jours. Envoi par Firebase Cloud Messaging, déclenché côté serveur : après une synchronisation demandée dans l'app, dès qu'un changement partagé est proposé ou appliqué, et le matin pour les rappels et les alertes de la synchronisation de la nuit. Aucun montant n'apparaît sur l'écran verrouillé si l'utilisateur active l'option « Notifications discrètes ».

## Écrans et navigation

L'app répond d'abord à « combien puis-je encore dépenser ? », et chaque chiffre s'ouvre sur ce qui le compose.

### Principes d'usage

- Une question par écran, la réponse en premier.
- Ce qui attend l'utilisateur vient à lui, avec le bouton qui le règle.
- Le futur est aussi visible que le passé : échéances à venir, solde de fin de mois.
- Annuler plutôt que confirmer ; la confirmation est réservée à ce qui est définitif.

### Les quatre onglets

| Onglet | Contenu |
| --- | --- |
| Accueil | L'anneau du mois : le disponible au centre, les dépenses sur le trait, un repère à faire tourner pour revoir chaque jour ou voir la fin du mois. Puis « À faire » (accords, reconnexions, remboursements, opérations à trier), les comptes, les échéances à venir et les budgets à surveiller. |
| Comptes | Le patrimoine, un bouton « Toutes les opérations », puis les comptes par type. Un compte s'ouvre sur ses opérations et la courbe de son solde ; on passe de l'un à l'autre sans revenir à la liste. |
| Opérations | Celles de tous les comptes, mélangées. Une seule barre de recherche comprend un nom, un montant ou une date (« Lidl, > 50 €, novembre »), avec des filtres par compte et par sens. |
| Budget | Les budgets, objectifs et provisions du mois. Un budget s'ouvre sur ses opérations et ses derniers mois. Un mois terminé commence par son bilan. « Au fil des mois » compare les mois entre eux. |

- Les espaces sont des pastilles en haut de l'accueil ; celle qui attend une réponse porte un point.
- L'avatar ouvre les paramètres, la cloche l'activité (les notifications des 90 derniers jours).
- Le **tri express** présente une par une les opérations sans catégorie, avec des suggestions tirées de l'historique ; celles du même libellé sont classées ensemble.
- Les montants se masquent d'un geste, pour ouvrir l'app en public.

### Le bilan d'un mois terminé

Le récap mensuel n'est pas un écran à part : un mois passé de l'onglet Budget raconte comment il s'est terminé, et tous les mois passés le font.

- **Ce qu'il en reste**, en une phrase : « Il vous est resté 821 € », ou de combien les dépenses ont dépassé les revenus. Puis l'écart avec d'habitude, et si les limites ont tenu.
- **Ce qui a changé** : les catégories qui ont coûté plus ou moins que la moyenne des trois mois précédents, cinq au plus, à la même échelle. Chacune s'ouvre sur ses opérations et ses derniers mois, avec un bouton pour lui fixer une limite.
- **Dépenses inhabituelles** : celles qui valent au moins le double de toutes les autres de leur catégorie sur ces trois mois, trois au plus.
- **Ce qui reste à trier** ce mois-là, avec le tri express limité à ce mois : un bilan n'est juste qu'une fois les opérations triées.

Un écart se tait sous 5 € ou 2 % d'un mois habituel, une dépense inhabituelle sous 20 € ou 5 %. Un mois n'est comparé qu'à des mois connus en entier : ni celui où l'historique de la banque commence, ni ceux d'avant l'ajout d'un compte utilisé depuis.

La notification du premier matin l'ouvre. Sur l'accueil, « Décembre est terminé » le propose pendant sept jours, jusqu'à ce qu'il ait été vu.

### Au fil des mois

Les statistiques ne sont pas un tableau de bord : une page de l'onglet Budget répond à « combien nous coûte un mois, et est-ce que ça monte ? », et chaque chiffre mène au mois ou à la catégorie qu'il résume.

- **Un mois, en une phrase** : « Un mois vous coûte 2 340 € », puis la tendance (« ces trois derniers mois : 140 € de plus par mois qu'il y a un an ») et ce qu'il reste (« il vous reste 310 € par mois, 9 mois sur 12 »). L'onglet Budget le dit déjà sur une ligne, qui ouvre la page.
- **Dépensé, revenus, épargné** : les trois chiffres d'un mois, en moyenne. Un appui sur l'un en fait le sujet de la page : la phrase et les traits le suivent.
- **Un trait par mois**, jusqu'à deux ans, avec le niveau d'un mois habituel. Le mois en cours se voit, sans compter dans les moyennes. Un appui sur un mois donne son chiffre et l'ouvre dans l'onglet Budget, avec son bilan.
- **Ce qui a changé** : les catégories qui coûtent plus ou moins sur les trois derniers mois qu'aux mêmes mois un an plus tôt, ou que sur les trois d'avant quand l'historique est plus court ; cinq au plus. Chacune s'ouvre sur ses opérations et ses derniers mois.
- **Où va l'argent** : les catégories qui pèsent le plus sur un mois habituel, avec leur part.
- **Quand l'historique est court**, la page le dit (« vos comptes sont connus depuis septembre ») et propose d'importer le fichier de la banque.

Les totaux de chaque mois sont ceux du serveur, les mêmes que dans l'onglet Budget. Comme pour le bilan, une moyenne ne compte que des mois connus en entier, et un écart se tait sous 5 € ou 2 %. Dans un espace partagé, la page montre ce que le budget commun montre déjà, rien de plus : ni détail par membre, ni compte perso.

### Le widget de l'écran d'accueil du téléphone

« Combien puis-je encore dépenser ? », sans ouvrir l'app.

- **Ce qu'il montre** : l'anneau du mois, le disponible, ce qu'il reste par jour, puis les budgets à surveiller, dépassés ou plus rapides que le mois. Il s'adapte à sa taille, d'une simple case haute au grand format.
- **Un espace par widget** : une pastille passe de l'espace personnel à celui du foyer ; deux widgets peuvent montrer chacun le leur.
- **Où il mène** : à l'accueil de cet espace, ou au budget touché.
- **À jour sans l'app** : il suit l'app quand elle est ouverte, se renouvelle toutes les quelques heures quand elle est fermée, et tourne sa page à minuit. Sans réseau, il dit de quel jour datent ses chiffres : « Disponible au 16 déc. ».
- **Ce que l'app cache, il le cache** : les montants masqués le restent, et une app verrouillée ne laisse voir qu'une phrase. Qui verrouille l'app peut choisir d'y montrer quand même ses montants : l'accueil le demande une fois, les paramètres permettent de changer d'avis. Il ne va jamais sur l'écran verrouillé.

L'app le propose dans ses paramètres et l'ajoute d'un geste, si le lanceur du téléphone le permet.

## Autres fonctionnalités et feuille de route

La V1 couvre l'usage quotidien à deux ; la V1.1 ajoute le confort ; la V2 prépare le produit.

| Fonctionnalité | Version | Pourquoi à ce moment-là |
| --- | --- | --- |
| Synchronisation bancaire, comptes manuels, épargne séparée | V1 | Socle de tout le reste |
| Espaces partagés, visibilité, accords et autorisation globale | V1 | Le cœur de l'usage à deux |
| Catégories, sous-catégories, règles apprises, découpage d'une transaction | V1 | Sans catégories fiables, aucun budget n'a de sens |
| Budgets, objectif d'épargne, projets à date, provisions | V1 | La demande de départ |
| Alertes de budget et rappel de reconnexion | V1 | Sans rappel, la synchro s'arrête en silence |
| Dépenses communes et équilibre | V1 | Utile dès le premier mois à deux |
| Détection des prélèvements récurrents et abonnements | V1 | Nécessaire au calcul du « Disponible » |
| Solde prévu en fin de mois | V1 | Se déduit des récurrents, coût faible |
| Verrouillage par empreinte | V1 | Données bancaires sur le téléphone |
| Mode hors-ligne en lecture | V1 | Demandé, et le cache local sert aussi à la rapidité |
| Contributions au prorata des revenus | V1.1 | Le réglage manuel suffit au début |
| Récap mensuel | V1.1 | Il faut un mois de données |
| Widget Android (Disponible, budgets proches du plafond) | V1.1 | Confort, une fois les écrans stables |
| Export et import CSV | V1.1 | Sauvegarde, analyse externe, et secours si l'accès à une banque s'arrête |
| Changements hors-ligne du quotidien (tri, répartition, solde d'un compte manuel, lecture des alertes), enregistrés au retour du réseau | V2 | La gestion des conflits mérite son propre jalon |
| Dépenses communes et remboursements hors-ligne | V2, ensuite | Il leur faut d'abord un garde-fou contre les doublons ; ils passeront par le même mécanisme |
| Votes, créations, budgets, provisions et réglages hors-ligne | Hors périmètre | Un accord donné sur un écran périmé s'appliquerait à autre chose que ce qui a été lu |
| Autres méthodes de connexion, multi-devise, iOS | V2 | Utiles pour un produit, pas pour vous deux |
| Statistiques sur plusieurs mois (tendances, comparaisons) | V2 | Il faut plusieurs mois d'historique |

## Architecture technique

Une app Flutter qui lit tout depuis une base locale, synchronisée avec Supabase ; le serveur seul parle aux banques et calcule budgets et alertes.

&#91;embedded content: architecture · téléphone, Supabase, services externes\]

L'app ne parle qu'à Supabase ; les Edge Functions, déclenchées chaque jour par pg\_cron, interrogent Enable Banking et envoient les notifications.

### Choix techniques

| Couche | Choix | Rôle |
| --- | --- | --- |
| App | Flutter (Dart 3), Material 3 | Interface, Android d'abord |
| État | Riverpod 3 avec génération de code | Injection de dépendances et état réactif |
| Navigation | go\_router | Routes typées, liens profonds (retour du consentement bancaire, invitations) |
| Modèles | freezed, json\_serializable | Classes immuables, unions scellées |
| Base locale | drift (SQLite) | Cache, hors-ligne, source unique pour l'interface |
| Backend | Supabase : Postgres, Auth, Realtime, Edge Functions (TypeScript/Deno), pg\_cron, Vault | Données, droits, banques, tâches planifiées, secrets |
| Connexion | google\_sign\_in + `signInWithIdToken` de Supabase | Connexion Google |
| Notifications | Firebase Cloud Messaging | Alertes envoyées par le serveur |
| Sécurité locale | local\_auth, flutter\_secure\_storage | Empreinte, jetons |
| Graphiques | fl\_chart | Barres de budget, évolutions |
| Traduction | gen-l10n, fichiers ARB fr et en | Textes, nombres et dates localisés |

### Principes d'architecture

- **Par fonctionnalité**, chacune en trois couches : `presentation` (widgets, contrôleurs Riverpod), `domain` (entités, cas d'usage, interfaces de dépôt, en Dart pur), `data` (dépôts, tables drift, client Supabase).
- **L'interface lit uniquement la base locale.** Les dépôts récupèrent les données de Supabase, les écrivent dans drift, et les écrans se mettent à jour par flux. Supabase Realtime pousse les changements d'un membre vers l'autre.
- **Calculs à un seul endroit.** Consommation des budgets, provisions, disponible, équilibre et seuils d'alerte sont calculés dans Postgres (vues et fonctions SQL), pour que l'app et les alertes serveur donnent toujours les mêmes chiffres. L'app met les résultats en cache. Seules des séries d'affichage (anneau du mois, courbe d'un solde, derniers mois) sont calculées sur le téléphone, à partir des opérations et calées sur les chiffres du serveur.
- **Argent en centimes entiers** (`int` côté Dart, `bigint` côté Postgres), jamais en virgule flottante ; un type `Money` (montant + devise) dans `core`.
- **Erreurs typées** : les dépôts renvoient un `Result<T, Failure>` (union scellée), pas d'exception qui traverse les couches.

### Structure du dépôt (monorepo)

```
budget/
  app/                      Flutter
    lib/
      app/                  bootstrap, router, thème
      core/                 Money, dates, Result, réseau, l10n
      features/
        auth/  spaces/  accounts/  transactions/
        categories/  budgets/  provisions/  sharing/
        alerts/  settings/
    l10n/                   app_fr.arb, app_en.arb
    test/  integration_test/
  supabase/
    migrations/             schéma SQL, RLS, vues, fonctions
    functions/
      _shared/bank/         BankDataProvider + EnableBankingProvider
      _shared/notifications/ textes et envoi des notifications
      bank-link/            démarre le consentement
      bank-callback/        termine le consentement
      bank-sync/            synchro planifiée et à la demande
      notify/               envoi des notifications en attente
      delete-account/       suppression du compte
    tests/                  pgTAP (règles d'accès)
  .github/workflows/        CI
```

### Parcours de connexion d'une banque

1. L'app appelle `bank-link`, qui demande à Enable Banking une URL de consentement.
2. L'utilisateur s'authentifie dans l'appli ou le site de sa banque.
3. La banque renvoie vers `bank-callback` (URL HTTPS), qui enregistre la session et les comptes, puis redirige vers l'app par un App Link Android.
4. `bank-sync` récupère l'historique ; l'app affiche les comptes dès que Realtime les pousse.

## Modèle de données

Tout est rattaché à un espace (`space`) : l'espace perso d'un utilisateur est un espace à un seul membre, ce qui donne un seul modèle pour le solo et le partagé.

| Table | Colonnes principales | Notes |
| --- | --- | --- |
| `profiles` | id (= auth.users), display\_name, avatar\_url, locale, monthly\_income\_cents, income\_visible | Créé à la première connexion |
| `spaces` | id, kind (personal, shared), name, budget\_month\_start\_day, shared\_expense\_mode, combined\_view | `combined_view` calculé depuis les accords |
| `space_members` | space\_id, user\_id, role (owner, member), trust\_all, joined\_at | `trust_all` = autorisation globale |
| `space_invitations` | id, space\_id, token, expires\_at, created\_by | Lien ou QR code |
| `bank_connections` | id, owner\_id, provider, provider\_session\_id, institution, consent\_expires\_at, status | Identifiants du fournisseur chiffrés dans Vault |
| `accounts` | id, connection\_id (null si manuel), owner\_space\_id, kind (checking, savings, investment), name, iban\_masked, currency, balance\_cents, balance\_at | Compte commun = rattaché à un espace partagé |
| `account_visibility` | account\_id, space\_id, level (hidden, balance, full) | Absence de ligne = caché |
| `transactions` | id, account\_id, provider\_tx\_id, fingerprint, booked\_at, value\_at, amount\_cents, currency, raw\_label, normalized\_label, status (pending, booked), transfer\_pair\_id, import\_id | Unicité sur (account\_id, provider\_tx\_id) puis fingerprint |
| `transaction_splits` | id, transaction\_id, category\_id, amount\_cents, space\_id, provision\_id | Une ligne par défaut ; plusieurs si découpage ; `space_id` différent = dépense commune |
| `account_imports` | id, account\_id, imported\_by, first\_on, last\_on, added\_count, old\_balance\_cents | Fichiers importés ; garde de quoi annuler le dernier |
| `categories` | id, space\_id (null = par défaut), parent\_id, name\_key ou name, icon, color, created\_by, system\_kind | `system_kind` : income, savings, transfer, uncategorized |
| `categorization_rules` | id, space\_id, match\_kind (exact, contains), pattern, category\_id, created\_by, hits | Une correction crée ou met à jour une règle |
| `budgets` | id, space\_id, category\_id (null = total), amount\_cents, rollover, valid\_from, valid\_to | Historisé par période de validité |
| `savings_goals` | id, space\_id, kind (monthly, project), target\_cents, due\_on, account\_id | Objectif d'épargne ou projet à date |
| `provisions` | id, space\_id, name, amount\_cents, category\_id, due\_months, match\_pattern, starts\_on | Part mensuelle et réservé calculés par vue |
| `alert_thresholds` | user\_id, budget\_id (null = modèle par défaut de l'utilisateur), percents | 80 et 100 créés à l'inscription ; un budget sans ligne suit le modèle |
| `alert_events` | budget\_id, user\_id, percent, month | Garantit une seule alerte par seuil et par mois |
| `settlements` | id, space\_id, from\_user, to\_user, amount\_cents, transaction\_id | Règlements entre membres |
| `contribution_plans` | space\_id, valid\_from, mode (equal, income\_ratio, custom), need\_cents, computed\_cents, due\_day, shares | Écrit quand tous l'ont accepté ; historisé par mois budgétaire ; sans mode = plus rien n'est demandé |
| `contributions` | transaction\_id, space\_id, user\_id, source (auto, manual, rejected) | De qui vient chaque virement vers le compte commun |
| `change_requests` | id, space\_id, author\_id, kind, payload, status, applied\_at | Demandes d'accord et historique des changements |
| `change_approvals` | request\_id, user\_id, decision, via\_trust\_all | Trace qui a accepté, et comment |
| `notification_settings` | user\_id, discreet, une colonne par type de notification, large\_expense\_cents | Réglages de chacun, créés à l'inscription |
| `space_alert_mutes` | user\_id, space\_id | Membre qui ne veut pas des alertes d'un espace |
| `notifications` | id, user\_id, space\_id, kind, payload, created\_at, read\_at, pushed\_at | Boîte de réception de l'app et file d'envoi |
| `devices` | token, user\_id, locale | Téléphones à prévenir ; illisible depuis l'app |

**Vues et fonctions SQL** : `v_budget_progress` (consommation par budget et par mois), `v_provision_status` (part mensuelle, réservé, manque), `v_space_header` (Solde, Réservé, Disponible), `v_balances_between_members` (équilibre). Toutes appliquent les règles de visibilité de l'utilisateur qui les interroge.

## Sécurité et confidentialité

Les règles de visibilité sont appliquées par Postgres (Row Level Security) et testées automatiquement ; aucun secret bancaire n'est jamais sur un téléphone.

### Droits d'accès dans la base

- RLS activée sur toutes les tables, sans exception. Une fonction `can_see_account(account_id)` centralise la règle : propriétaire, membre de l'espace du compte commun, ou niveau de visibilité « balance » ou « full » accordé à un espace dont on est membre.
- Les transactions d'un compte au niveau « balance » ne sont jamais renvoyées ; seule une transaction découpée vers un espace partagé est visible de ses membres.
- Les vues utilisent `security_invoker` pour hériter des règles de l'utilisateur qui les interroge.
- Les écritures sensibles (changement de réglage partagé, accord, autorisation globale) passent par des fonctions RPC qui vérifient les droits et enregistrent l'historique, jamais par un `update` direct.
- Chaque règle est couverte par un test pgTAP : un scénario par niveau de visibilité, par rôle et par cas de sortie d'un espace.

### Secrets

- Clé privée Enable Banking et identifiants de session bancaire : uniquement dans Supabase Vault, lus par les Edge Functions.
- La clé `service_role` ne quitte jamais le serveur ; l'app n'utilise que la clé publique et le jeton de l'utilisateur.
- Les Edge Functions vérifient le jeton de l'utilisateur et le propriétaire de la connexion bancaire avant chaque appel.

### Sur le téléphone

- Verrouillage par empreinte (ou code de l'appareil) à l'ouverture et après 5 minutes en arrière-plan, activable dans les paramètres.
- Base drift chiffrée (SQLite3 Multiple Ciphers), clé dans le Keystore Android via flutter\_secure\_storage. Elle appartient à la session : se déconnecter, ou perdre sa session, l'efface, et elle ne part dans aucune sauvegarde.
- Écrans masqués dans la liste des applications récentes et captures refusées (`FLAG_SECURE`). La variante `dev` ne masque que la liste, et à partir d'Android 13, pour que les testeurs puissent envoyer des captures.
- Option « Notifications discrètes » : aucun montant sur l'écran verrouillé.
- Le widget ne reçoit que ce qu'il affiche, et le garde chiffré ; se déconnecter, verrouiller ou masquer les montants efface aussitôt ce qu'il montrait.

### Données personnelles

- Suppression de compte depuis l'app : comptes, transactions, règles et connexions bancaires effacés ; consentements révoqués chez le fournisseur. La personne quitte d'abord ses espaces partagés, puis ses dépenses y disparaissent de l'historique sans changer ce que les autres membres se doivent.
- Export de ses données, dans les paramètres et avant de supprimer son compte : un fichier CSV pour les opérations, les comptes, les budgets, les objectifs, les paiements réguliers, les règles et les remboursements, réunis dans un zip. Les opérations d'un compte ou d'une recherche s'exportent aussi seules. Tout marche sans réseau ; Zeni sait relire ses propres fichiers.
- Projet Supabase hébergé dans une région de l'Union européenne.

## Hors-ligne, traduction, distribution et qualité

L'app s'ouvre sans réseau en affichant les dernières données, existe en français et en anglais dès la V1, et se distribue par Firebase App Distribution pendant les tests.

### Hors-ligne

Sans réseau, Zeni montre vos dernières données et garde sur le téléphone les gestes du quotidien, qu'elle enregistre toute seule dès que la connexion revient.

- **Bandeau.** En bas de chaque écran : « Pas de connexion — données du \<date et heure>, elles peuvent ne pas refléter l'état actuel de vos finances. » Il disparaît à la première actualisation réussie.
- **Ce qui marche sans réseau.** Trier une opération (aussi avec le tri rapide), la répartir entre plusieurs catégories, noter le solde d'un compte manuel, lire ses alertes.
- **Ce qui attend.** Tout le reste dit en une phrase qu'il attend la connexion : créer quoi que ce soit, voter, partager une dépense, noter un remboursement, changer un budget. Saisir une opération à la main n'existe pas encore : le solde du compte sert aux espèces.
- **Ce que l'on voit.** La ligne change aussitôt, avec une petite horloge « Pas encore enregistré » et un bouton Annuler. Le bandeau compte les changements gardés ; un appui les liste.
- **Les totaux ne devinent rien.** Budgets, disponible et patrimoine gardent les derniers chiffres sûrs, avec la mention « Sans vos derniers changements ».
- **Au retour du réseau.** Rien à faire, aucun message : les horloges partent et les totaux se recalculent.
- **Si quelque chose a changé entre-temps.** Le serveur compare ce que le téléphone affichait à ce qu'il a maintenant, jamais des heures. Un choix fait ailleurs à la main reste (une catégorie, une répartition, un solde) ; ce qu'une règle ou la banque a trié entre-temps cède. Une carte en tête de « À faire » le dit, avec le bouton qui remet votre choix en un appui.
- **Ce qui ne peut plus s'enregistrer.** L'opération n'est plus là (la banque a remplacé une opération en attente, le compte a changé d'espace, vous avez quitté l'espace), la catégorie a été supprimée, le compte manuel a disparu ou est désormais relié à une banque, la dépense est devenue entièrement commune : le changement revient dans « À faire » avec ce qu'il reste à faire. Une opération cachée répond comme une opération qui n'existe pas.
- **Jamais deux fois, jamais en silence.** Chaque changement porte un numéro fait par le téléphone : le serveur l'enregistre une seule fois et redonne la même réponse si le téléphone redemande, même des mois plus tard. S'il ne peut pas l'être, il revient dans « À faire ».
- **Les règles restent celles du réseau.** Un changement envoyé plus tard passe par les mêmes contrôles qu'en ligne : il faut être membre de l'espace du compte, et un changement gardé par une autre personne sur le même téléphone n'est jamais envoyé.
- **Déconnexion.** S'il reste des changements gardés, l'app prévient qu'ils seront perdus avant de vous déconnecter.

### Traduction

- Français et anglais dès le départ (fichiers ARB, `gen-l10n`), aucun texte en dur dans les widgets (règle de lint).
- Montants, dates et pourcentages formatés selon la langue (`intl`).
- Catégories par défaut stockées par clé de traduction (`name_key`), catégories créées stockées telles que saisies.
- Langue de l'app = langue du téléphone, modifiable dans les paramètres.

### Distribution

- Pendant les tests : Firebase App Distribution (gratuit). Chaque version est envoyée par la CI ; vous recevez un e-mail et l'installez depuis l'app Firebase App Tester.
- Plus tard : Google Play Console, piste de test interne, puis publication. Les plantages sont suivis par Firebase Crashlytics, sans aucune donnée financière dans les rapports : le type de l'erreur et sa place dans le code, jamais son texte. L'accord est demandé la première fois qu'il y a un rapport à envoyer, pas avant, et se change dans les paramètres ; d'ici là, rien ne quitte le téléphone. Le retour du consentement bancaire et les App Links passent par une adresse Firebase Hosting gratuite (.web.app), remplaçable par un domaine propre (VPS prévu en 2027).
- Deux variantes de build (`dev` sur un projet Supabase de test avec la sandbox Enable Banking, `prod` sur le projet réel), installables côte à côte.

### Qualité du code

- Lint strict (`very_good_analysis`), formatage imposé, aucun avertissement accepté en CI.
- Couverture de 100 % exigée sur la couche domain, bloquante en CI. Tests unitaires sur `domain` et les dépôts (mocktail), tests de widgets sur les écrans clés. Les parcours des utilisateurs se jouent dans l'app entière, sur un faux serveur dont les hypothèses sont vérifiées contre le vrai schéma : captures d'écran comparées, accessibilité, gestes au hasard (voir `docs/app.md`).
- Tests SQL pgTAP sur les règles d'accès et les vues de calcul (provisions, disponible, équilibre).
- CI GitHub Actions : analyse, tests, migrations Supabase appliquées sur une base éphémère, build de l'APK, envoi sur App Distribution.
- Un fichier `CLAUDE.md` à la racine décrit les conventions, pour que Claude Code les suive.

## Jalons de livraison

Huit jalons, chacun installé sur vos deux téléphones et utilisable avant de passer au suivant ; chaque jalon correspond à une ou plusieurs sessions Claude Code.

1. **Socle** — monorepo, projet Flutter, variantes dev/prod, lint, CI, Firebase App Distribution, projet Supabase (région UE), connexion Google, profil, espace perso créé automatiquement, français/anglais, thème.
   - Terminé quand : vous vous connectez tous les deux sur une app installée par App Distribution.
2. **Banques** — `BankDataProvider`, Edge Functions de liaison et de synchronisation, tâche quotidienne, comptes manuels, types de comptes, écran Comptes et Patrimoine, date d'expiration du consentement.
   - Terminé quand : tous vos comptes (Boursorama, Crédit Agricole, BNP Paribas) sont liés et leurs soldes justes ; la liste de ce que chaque banque fournit est vérifiée.
3. **Transactions et catégories** — liste et détail des transactions, dédoublonnage, virements internes, catégories et sous-catégories, icônes, règles par défaut et apprises, découpage.
   - Terminé quand : un mois de transactions est catégorisé à plus de 90 % sans intervention après une semaine de corrections.
4. **Budgets** — budgets de catégorie, objectif d'épargne, projets à date, mois budgétaire, vues SQL de calcul, écran d'accueil.
   - Terminé quand : les montants de l'accueil correspondent à un calcul fait à la main sur un mois réel.
5. **Provisions et récurrents** — provisions, rapprochement à l'échéance, détection des prélèvements récurrents et abonnements, en-tête Solde / Réservé / Disponible, solde prévu en fin de mois.
   - Terminé quand : une provision de test traverse une échéance sans être comptée deux fois.
6. **Partage** — espaces partagés, invitations, compte commun, visibilité à trois niveaux, « Total », vue combinée, demandes d'accord, autorisation globale, historique, Realtime, tests pgTAP complets.
   - Terminé quand : tous les tests d'accès passent et un compte caché reste invisible depuis l'autre téléphone.
7. **Dépenses communes** — marquage, répartition, équilibre, règlements, mode réglable de l'espace.
   - Terminé quand : l'équilibre d'un mois réel est juste.
8. **Alertes et finitions V1** — seuils configurables (80 % et 100 % par défaut), rappels de reconnexion, notifications, empreinte, base chiffrée, mode hors-ligne avec bandeau, suppression de compte.
   - Terminé quand : un mois complet d'utilisation réelle sans retour bloquant.

Ensuite, V1.1 : contributions au prorata, récap mensuel, widget, export et import CSV.

Puis, V2 :

9. **Changements hors-ligne** — trier, répartir, noter le solde d'un compte manuel et lire ses alertes sans réseau ; envoi au retour de la connexion, une seule fois, avec une réponse du serveur pour chaque cas (enregistré, choix fait ailleurs gardé, opération, catégorie ou compte disparu, refusé).
   - Terminé quand : un changement fait dans le métro arrive une seule fois, et un choix fait entre-temps sur l'autre téléphone n'est jamais écrasé sans le dire.

### Démarrer dans Claude Code

Copier ce cahier des charges dans `docs/SPECS.md` du dépôt, puis demander le jalon 1 en citant la section concernée. Un jalon par session, avec relecture et installation avant le suivant.

## Outillage et identité

Le code vit dans un dépôt GitHub privé ; Claude Code tourne dans le terminal du développeur, avec Flutter, l'émulateur et un Pixel en USB.

### Plugins Claude Code à installer

| Plugin | Éditeur | Apport |
| --- | --- | --- |
| Dart and Flutter | Équipe Flutter (officiel) | Serveur MCP Dart : analyse, tests, lancement et rechargement de l'app ; skills de tests, routing, localisation |
| supabase | Supabase (officiel) | MCP Supabase (migrations, logs, Edge Functions) et bonnes pratiques Postgres |
| Flutter Skills | Communauté | Skills alignés sur cette stack : Riverpod 3, drift, argent en objets valeur, résultats typés, i18n, CI |
| firebase | Google (officiel) | Configuration FCM, Crashlytics, App Distribution, Hosting |
| github | GitHub (officiel) | Issues, pull requests, suivi de la CI |
| feature-dev | Anthropic | Déroulé exploration, conception, revue pour chaque jalon |
| code-review | Anthropic | Revue automatique de chaque pull request |

Écarté : Very Good AI Flutter Plugin, centré sur BLoC, dont les conventions entreraient en conflit avec Riverpod. À ajouter avant la V1 publique : une revue de sécurité (plugin Spec Security Review ou équivalent).

### Connecteurs claude.ai utiles

- **Supabase** : consulter le schéma et les données de test depuis une conversation.
- **Figma**, le jour où les maquettes existent.

### Nom et identifiant

- **Nom : Zeni.** Zeni (銭) veut dire « l'argent » en japonais, et le mot contient « zen ».
- **Identifiant Android : io.github.quentinemusee.zeni** ; variante de développement io.github.quentinemusee.zeni.dev, installable à côté. Il suit la convention du domaine inversé avec un domaine que le développeur possède déjà (quentinemusee.github.io). Il devient définitif dès la première publication sur le Play Store : à remplacer avant cette publication si un domaine dédié à Zeni est acheté.

## Risques et points ouverts

Le principal risque est la dépendance à un accès bancaire gratuit qui peut changer de conditions, comme GoCardless l'a fait en fermant ses inscriptions.

| Risque | Effet | Parade |
| --- | --- | --- |
| Enable Banking modifie ou supprime le mode restreint gratuit | Plus de synchronisation | Interface `BankDataProvider` ; import du fichier CSV de la banque |
| Une banque ne fournit pas un type de compte (livrets, placements) par la DSP2 | Solde manquant | Comptes manuels ; vérification banque par banque au jalon 2 |
| Historique limité au premier lien (souvent quelques mois) | Pas d'historique ancien | Import du fichier CSV de la banque |
| Consentement expiré sans reconnexion | Données figées sans le savoir | Rappels quotidiens 7 jours avant ; bandeau « synchronisation arrêtée » |
| Projet Supabase gratuit mis en pause après 7 jours d'inactivité | App inaccessible | La synchro quotidienne génère de l'activité ; surveillance de l'e-mail d'avertissement |
| Erreur dans une règle RLS | Fuite d'un compte caché vers l'autre membre | Tests pgTAP obligatoires en CI sur chaque règle |
| Produit public | Contrat Enable Banking payant, ou enregistrement PSIC auprès de l'ACPR | Décision reportée au lancement du produit |

### Points à trancher pendant le développement

- Liste exacte des catégories et règles par défaut (proposition à valider au jalon 3).

Tranché depuis : la couleur de marque est un vert jade, et l'icône un trait de pinceau en anneau, celui de l'accueil ; le verrouillage automatique vient après 5 minutes.

### Sources

- [Enable Banking – comptes liés en mode restreint](https://enablebanking.com/docs/api/linked-accounts/)
- [Firefly III – mode restreint gratuit d'Enable Banking](https://docs.firefly-iii.org/tutorials/data-importer/eb/)
- [Firefly III – fermeture des inscriptions GoCardless](https://docs.firefly-iii.org/how-to/data-importer/import/gocardless/)
- [Supabase – mise en pause des projets gratuits](https://supabase.com/docs/guides/platform/project-pausing)
- [ACPR – instruction sur l'enregistrement des PSIC](https://acpr.banque-france.fr/sites/default/files/media/2024/11/20/20241120_instruction_2019-i-22.pdf)
