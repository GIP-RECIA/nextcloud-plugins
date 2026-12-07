## La conf de loadGroupFolders.
La déclaration des groupes et de leurs associations aux GroupFolders ce fait dans le fichier 'config.yml'.

### Micro rappel de la syntaxe yaml et conventions ([ref wikipedia](https://en.wikipedia.org/wiki/YAML)).
Les paramètres sont déclarés avec la syntaxe "clé: valeur";
ainsi 

	nom: GIP-RECIA

associe la valeur "GIP-RECIA" à la clé *nom*.
La valeur peut être une liste de valeurs ordonnées, l'ordre a de l'importance !

Ainsi 

	permF:
		- write
		- delete
		- share

déclare une liste de droit, chaque élément d'une liste est indenté (2 espaces au moins) et signalé par un '-', à ne pas oublier.

Une liste vide doit avoir pour valeur []:

	permF: []

Chaque élément d'une liste de valeurs peut être un sous-ensemble de "cle:valeur", par exemple:

	etabs:
		- nom: GIP-RECIA
		  siren: 18450311800020
		  ldapFilterGroups: ....
	      regexes: ...

Ici l'ordre des clés ***nom***, ***siren***, ***ldapFilterGroups*** et ***regexes*** n'a pas d'importance sémantique , mais pour plus de lisibilité, on respectera toujours le même ordre.


Les traitements respecteront les ordres des listes.
Ainsi les établissements seront traités  dans l'ordre de leurs déclarations.
De même pour les regexes, c'est important : chaque regex filtre tous les groupes Grouper avant de passer à la suivante, donc les groupes NC et GroupFolders sont créés dans l'ordre de leurs déclarations.


Pour factoriser la même conf, on peut utilisé les ancres et alias  de yaml; les nœuds signalés par une esperluette (&identifiant)
peuvent être  référencés avec un astérisque (*identifiant). Tout l'arbre sous '&identifiant' sera comme recopié sous le nœud marqué '*identifiant'




### Les paramètres:
Dans l'ordre d'utilisation (avec la bonne indentation):

**etabs**: Liste des établissements à traiter.  
	C'est la racine de l'arborecence des paramètres.

- **nom**: Nom de l'établissement, ne sert qu'à titre indicatif.

- **siren**: siren de l'établissement, pour lequel on créé les GF.

- **regexEtabs**: pour selectionner les établissements du fichier allEtabs.txt, pour lesquels on créé les GF. 

	ce paramètre ne sert que si ***siren*** est absent.  

- **ldapFilterList**: Liste de filtre ldap à appliquer associé au regexes de deduction de groupe.
	Une requête ldap sera executées pour chaque élément de cette liste (dans l'ordre).
	- **ladpFiltrerGroups**: filtre ldap pour retrouver les groupes, de l'établissement, qui nous intéresses.  
		La recherche se fait sur la branche `ou=groups`.

		Dans le filtre on peut utiliser les variables `$uai` et `$siren`, instanciées avec l'étab de travail.

	- **regexes**: liste de ***regex*** pour filtrer les groupes Grouper obtenus par la recherche donnée par ***ladpFiltrerGroups***.

		- **regex**: une regex, si elle match on créer les groupes et folders associés.

		- **last**: permet de sortir le groupe Grouper testé, avec les ***regex*** de même niveau (), de la liste des groupes.  
		2 valeurs possibles:
			- `ifMatch`:	le groupe est sorti après les traitements ssi il vérifie la ***regex*** de même niveau;  
			Il ne sera donc pas testé avec les regexes suivantes.
			- `ifNoMatch`: le groupe est sorti sans traitements ssi il ne vérifie pas la **regex** de même niveau.  

				Permet de sortir des traitements suivants un groupe ne respectant pas la ***regex***.
		
		- **$NomVar**: Permet de créer une variable locale, utilisable dans la sous-arborescence.

		- **uai**: Pour définir un nouvel uai auquels les groupes NC seront ratachés.

			Utile pour les GF d'une collectivité qui monte des sous-GF d'établiissement scolaire.  

		- **groups**: liste des groupes NC à créer ssi la ***regex*** match le groupe Grouper.  
			- **group**: Format (à la printf du C) pour déduire le nom du groupe NC à créer, à partir des groupements de la ***regex*** qui match le groupe Grouper.

			- **folders**: liste des GroupFolder à créer associés aux groupes NC donnés par ***group***.
				- **folder**: Format (à la printf du C) pour déduire le nom du GroupFolder à créer (point de montage).
						si c'est un tableau le nom du GF sera la concaténation de chaque élement séparé par un `/`. 

				- **permF**: liste des permisions du groupe NC sur le GF;  
						3 valeurs possibles:
					- `write`
					- `delete`
					- `share`
				
					sans **permF** le GF ne sera pas créé, si aucune permission mettre la liste vide `[]`.
				- **quotaF**: Quota en Go associé au GF, obligatoire pour créer le GF.

			- **admin**: regex qui filtre parmis tous des GroupFolders existant ceux sur lesquels le groupe NC donné par ***group*** aurra des droits d'administration.

### Exemple et raccoursi.
Pour les paramètres de listes ***ldapFilterList*** ***groups*** et ***folders***, si la liste contient qu'un élément
on peut omettre le paramètre de liste et déclarer son contenu directement dans son contenant (resp ***ldapFilterGroups*** ***regex*** et ***group***)
Par exemple:

      - regex: '^coll:Collectivites:(GIP-RECIA):groupes_locaux:(ASC):(ASC_[^:]+)$'
        groups:
          - group: '%2$s.%1$s'
            folders:
              - folder: 'ASC'
                permF: []
                quotaF: 1
          - group: '%3$s.%1$s'
            folders:
              - folder: 'ASC/%3$s'
                permF:
                  - write
                  - share
                  - delete
                quotaF: 100
      - regex: '^coll:Collectivites:(GIP-RECIA):groupes_locaux:(ASC):(ASC_Bureau)$'
        groups:
          - group: '%3$s.%1$s'
            admin: '^ASC(/.*)?$'

Peut se réécrir en:      

      - regex: '^coll:Collectivites:(GIP-RECIA):groupes_locaux:(ASC):(ASC_[^:]+)$'
        groups:
          - group: '%2$s.%1$s'
            folder: 'ASC'
            permF: []
            quotaF: 1
          - group: &groupA '%3$s.%1$s' 
            folder: 'ASC/%3$s'
            permF:
              - write
              - share
              - delete
            quotaF: 100
	  - regex: '^coll:Collectivites:(GIP-RECIA):groupes_locaux:(ASC):(ASC_Bureau)$'
        group: *groupA
        admin: '^ASC(/.*)?$'

Dans cette exemple, on voit que tous les groupes Grouper qui match la 1re ***regex*** vont créer le GroupFolder `ASC` et un autre, fonction de son nom (`ASC/...`).  
Le GF `ASC` ne sera créé qu'une fois, avec le 1er groupe  Grouper, qui match, mais tous les groupes compatibles suivants lui seront associés.  
C'est la façon pour associer plusieurs groupes Grouper à un même GF.

La dernière ***regex*** ne créé pas de GF, mais elle permet de donner les droits admin aux membres de `ASC_Bureau` sur tous les GF créés par la 1re ***regex***.
Elle doit être positionée en dernier pour que les GF soient créés avant son application.

### Exemple complet:

	---

	etabs:
	- nom: CD45-LOIRET
	  siren: 22450001700013
	  ldapFilterList:
	    - ldapFilterGroups: '(cn=coll:Collectivites:CONSEIL DEPARTEMENTAL DU LOIRET_22450001700013:groupes_locaux:Echanges etablissements:Managers)'
	      regex: '^coll:Collectivites:(CONSEIL DEPARTEMENTAL DU LOIRET)_22450001700013:groupes_locaux:Echanges etablissements:Managers$'
	      last: ifMatch
	      group: &group45 'Echanges etablissements.CONSEIL DEPARTEMENTAL DU LOIRET' # création du groupe NC: 'Echanges etablissements.CONSEIL DEPARTEMENTAL DU LOIRET'
	      folder: &folder45 'Échanges CD45-établissements' 							# création du folder 'Échanges CD45-établissements'
	      permF: 																	# droit du groupe 'Echanges etablissements.CONSEIL DEPARTEMENTAL DU LOIRET' sur le folder 'Échanges CD45-établissements'
	        - write
	        - share
	        - delete
	      quotaF: 50
		- ldapFilterGroups: '(|  (cn=clg45:Etablissements:*:Administratifs:_DIRECTION:CHEF D ETABLISSEMENT)
								(cn=clg45:Etablissements:*:Administratifs:_PERSONNELS ADMINISTRATIFS:GESTIONNAIRE)
								(cn=clg45:Etablissements:*:Administratifs:_PERSONNELS ADMINISTRATIFS:SECRETAIRE GENERAL)
							)'
		  regexes:
			- regex: '^clg45:Etablissements:([^_:]+\_(\d{7}\w)):Administratifs:\_DIRECTION:(CHEF D ETABLISSEMENT)$'
			  last: ifMatch
			  uai: '%2$s'
			  groups: &groupsEtab45
				- group: '%3$s.%1$s' 			# création des groupes NC: 'CHEF D ETABLISSEMENT.nomEtab_uai'
				  folders:
				    - folder: *folder45 		# droit du groupe est lecture sur Échanges CD45-établissements
					  permF: []
					- folder: &folderEtab45 	# création des folders: 'Échanges CD45-établissements/nomEtab_uai'
						- *folder45
						- '%1$s'
					  quotaF: 50
					  permF:  					# droits des groupes 'CHEF D ETABLISSEMENT.nomEtab_uai' sur les folders 'Échanges CD45-établissements/nomEtab_uai'
						- write
						- delete
				- group: *group45 				# donne au groupe 'Echanges etablissements.CONSEIL DEPARTEMENTAL DU LOIRET'
				  folder: *folderEtab45 		# les droits sur les folders 'changes CD45-établissements/nomEtab_uai'
				  permF:
					- write
					- delete
			- regex: '^clg45:Etablissements:([^_:]+\_(\d{7}\w)):Administratifs:\_PERSONNELS ADMINISTRATIFS:(GESTIONNAIRE|SECRETAIRE GENERAL)$'
			  last: ifMatch
			  uai: '%2$s'
			  groups: *groupsEtab45 			# même traitement pour les groupes NC: 'GESTIONNAIRE.nomEtab_uai' que celui des groupes 'CHEF D ETABLISSEMENT.nomEtab_uai'

												# les règles pour tous les etablissements identifiés par leurs UAI
	- regexEtabs: '(?P<uai>\d{7}\w)' 			# cette regex s'applique sur chaque lignes non commentées du fichier allEtabs.txt,   
	  ldapFilterGroups: '(cn=*:Etablissements:*_$uai:groupes_locaux:nextcloud:*)' # utilisation de la variable $uai 
	  regexes: 
		- regex: '^[^_:]+:Etablissements:([^_:]+\_(\d{7}\w)):groupes_locaux:nextcloud:(\w+):(adminGF)$'
		  last: ifMatch							# indispensable pour ne pas tester un groupe qui match avec la regex suivante
		  group: '%3$s.admin.%1$s.GF'			# création du groupe NC: 'STEM_GROUPER.admin.NOM_ETAB_UAI.GF'
		  folder: &fetab '%3$s.%1$s'			# création du GF: 'STEM_GROUPER.NOM_ETAB_UAI'
		  permF:								# les permissions du groupe NC sur le GF
			- write
			- share
			- delete
		  quotaF: 100
		  admin: *fetab 						# declare le groupe NC comme admin du GF

												# creation des autres groupes accèdants au GF 
		- regex: '^[^_:]+:Etablissements:([^_:]+\_(\d{7}\w)):groupes_locaux:nextcloud:(\w+):(\w+)$'
		  group: '%3$s.%4$s.%1$s.GF'			# creation du groupe NC : 'STEM_GROUPER.GROUP_GROUPER.NOM_ETAB_UAI.GF'
		  folder: '%3$s.%1$s'					# si folder 'STEM_GROUPER.NOM_ETAB_UAI' déjà créé on 
		  permF: []								# donne le droit de lecture au groupe
		  										# si folder pas créé on le créé, mais personne ne pourra le modifier.
	...
