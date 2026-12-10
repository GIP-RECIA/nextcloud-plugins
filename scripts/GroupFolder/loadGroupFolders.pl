#!/usr/bin/perl

=encoding utf8

=head1 NAME

	loadGroupFolder.pl
	version 1.0
	charge les groupes ldap pour créer les groupes NC avec leurs groupFolders associés.

=head1 SYNOPSIS

	loadGroupFolder.pl [-t] [-q] [-u] [-f filename.yml] [-l loglevel] (up|all|(siren|uai)...)

	Options:
	-t test la conf uniquement, sans (up|all|siren) sort la résolution interne de la conf yaml.
	-f fixe le fichier de conf avec les regexes
	-l niveau de log : 1:error 2:warn 3:info 4:debug 5:trace ; par defaut est à 2.
	-q force la mise à jour des quotas sinon les quotas de la conf sont les quotas minimums (ne peuvent pas faire diminuer les quotas de la base)
	-u importe les utilisateurs des établissements modifiés à l'aide de loadEtab.pl.
	up traite les étabs du fichier des timestamps ayant des groupes modifiés.
	all traite tous les étabs du fichier de conf, sans vérifier les timestamps. 
	siren des étabs à traiter sans vérifier les timestamps.

=cut

use strict;
use utf8;
binmode STDOUT, ':encoding(UTF-8)';
binmode STDERR, ':encoding(UTF-8)';

use FindBin;
use lib $FindBin::Bin;
use MyLogger ; # 'DEBUG';
#use Filter::sh "tee " . __FILE__ . ".pl"; # pour  debuger les macros
use DBI();
use Net::LDAP; #libnet-ldap-perl
use Pod::Usage qw(pod2usage);
use YAML::XS 'LoadFile'; #libyaml-libyaml-perl
use Data::Dumper;
use Getopt::Long;
use sigtrap 'handler' => \&END, 'HUP', 'INT','ABRT','QUIT','TERM';

use util;

use Folder;
use Group;
use Etab;
use GroupFolder;
use Variables;

my $fileYml = "groupFolder.yml";
my $fileEtab = "allEtab.txt";
my $test = 0;
my $loglevel;
my $forceQuota;
my $userLoad;

local $YAML::XS::ForbidDuplicateKeys = 1; # ne marche pas vraiement
{
	my $cpt;
	my %orderTags = map(($_, $cpt++) ,qw/suffixGroup var etabs nom siren regexEtabs ldapFilterList ldapFilterGroups regexes regex last uai groups group quotaG admin folders folder permF quotaF/);
	sub orderTags {
		my @ary;
		my $decalage = 0; #le decalage du au variable nommées genre \maVar
		my $poslast = $orderTags{last}; # on les mets derriere lasr
		for ( keys %{shift()} ){
			my $idx = $orderTags{$_};
			if ($idx eq undef) {
				if (/^(\$\w+)/) {
					$decalage++;
					$idx = $poslast + $decalage;
					 for (my $i = @ary; $i > $idx;) {
						 $ary[$i] = $ary[--$i];
					 }
				} else {
					§FATAL "Mauvaise clé dans le fichier de conf: $_, $idx" if  ($idx eq undef);
					§FATAL "Doublon de clé dans le fichier de  conf: $_" unless $ary[$idx] eq undef; # inopérant le doublon est gérée par ecrassement avant
				}
			} else {
				if ($idx > $poslast) {
					$idx += $decalage;
				}
			}
			
			$ary[$idx] = $_;
		}
		return [ grep $_ , @ary ];
	}
}

MyLogger->level(2, 1);

unless (@ARGV && GetOptions ( "f=s" => \$fileYml, "t" => \$test, "l=i" => \$loglevel, "q" => \$forceQuota, "u" => \$userLoad) ) {
	my $myself = $FindBin::Bin . "/" . $FindBin::Script ;
	#$ENV{'MANPAGER'}='cat';
	pod2usage( -message =>"ERROR:	manque d'arguments", -verbose => 1, -exitval => 1 , -input => $myself, -noperldoc => 1 );
}

my $configFile;
if ($fileYml =~ /\//) {
	$configFile = $fileYml;
} else {
	$configFile =  ${util::PARAM}{'NC_CONF'}. "/$fileYml";
}

unless (-f $configFile) {
		 §FATAL "yml file : $configFile not Found !";
}
my $config = LoadFile($configFile);

my $loadUserCommande = ${util::PARAM}{'NC_SCRIPTS'}. '/loadEtabs.pl ';
#print "l'entrée: ", Dumper($config);

my $logsFile = $config->{logsFile};

unless ($logsFile) {
	$logsFile = ${util::PARAM}{'NC_LOG'}. '/Loader/groupFolders.log'
}
my $jour = util->jour();
$logsFile =~ s/\.log/\.$jour\.log/;

MyLogger->file('>>' . $logsFile);

if ($test) {
	MyLogger->level(5, 1);
} else {
	die "Error config " unless ${util::PARAM}{'NC_DATA'};
	if ($loglevel) {
		MyLogger->level($loglevel, 2);
	}
}

my $isEtabList;
my $traitementComplet=0;
my $useTimeStamp = $ARGV[0] eq 'up';

unless ($useTimeStamp) {
	if ($ARGV[0] eq 'all') {
		$traitementComplet = 1;
	} elsif (@ARGV) {
		$isEtabList = join " " , @ARGV;
	} else {
		$test++;
	}
}

§LOG "-------- Start $0 " , join(" ", @ARGV), ' --------';
if ($isEtabList) {
	§INFO "tient compte que des étabs : $isEtabList";
}
§INFO "configFile= ", $configFile;
§INFO "logsFile= ", $logsFile;

my $timestampFile = $config->{timestampFile};
unless ($timestampFile) {
	$timestampFile = ${util::PARAM}{'NC_LOG'}. '/groupFoldersTime.csv'
}

§INFO "timestampFile= ", $timestampFile;

my %etabTimestamp;
if (-f $timestampFile ) {

	open TS, $timestampFile or §FATAL  $!, " $timestampFile" ;
	while (<TS>) {
		chomp ;
		my ($siren, $time, $nom) = split('\s*;\s*');
		if ($siren) {
			$time =~ s/\s*//g;
			if (! exists $etabTimestamp{$siren} || $etabTimestamp{$siren} lt $time) { 
				$etabTimestamp{$siren} = $time;
			}
		}
	}
	close TS;
} else {
	§WARN "timestampFile, $timestampFile,  inexistant !\n";
}

my $newTimeStampLdap = util->timestampLdap(time);

if ($test) {

	if ($test > 1) {
		YAML::XS::LibYAML->can('libyaml_version') and
		print 'YAML::XS version ' , YAML::XS::LibYAML::libyaml_version(), "\n";
		local $Data::Dumper::Indent= 1;
		local $Data::Dumper::Deepcopy = 1;
		local $Data::Dumper::Sortkeys = \&orderTags;
		§WARN "Mode Test seulement : \n", Data::Dumper->Dump([$config], ["config"]);
		my $etabVariables = Variables->new();
		my $cpt=0;
		foreach my $confEtab (@{$config->{etabs}}) {
			for my $id (listEtabByRegex($confEtab)) {
				if (length($id) == 8 ) {
					$etabVariables->add({'$uai'.$cpt++, "$id"});
				} else {
					$etabVariables->add({'$siren'.$cpt++, "$id"});
				}
			}
		}
		§FATAL "Mode Test seulement \n",  Dumper($etabVariables);
	}
	§INFO "Mode Test : Dump du fichier de conf";
	§INFO Dumper($config);
	§INFO "Mode Test : Affichage des timestamps : ";
	§INFO Dumper(\%etabTimestamp);

	§INFO "Mode Test : on fait les calculs sans executer les commandes occ ";
	util->testMode();
} 

if ($forceQuota) {
	GroupFolder->forceQuota(1);
}

my $suffixGroup = $config->{suffixGroup};
##### debut du travail ######

Folder->readNC;

my %etabForLoad;
my $cpt = 0;
my $fin = 0;

until ($fin++) {
	$cpt++; # multiples iterations, au cas ou l'annuaire est en cours de mise a jour 
	§DEBUG "------------------- nouvelle Itération $cpt ------------------"; 
	foreach my $confEtab (@{$config->{etabs}}) {
		if (&traitementEtab($confEtab)) {
			$fin = 0 if $useTimeStamp;
		}
	}
	§DEBUG "-------------------- fin Itération $cpt ------------------";
}

if  ($traitementComplet ) {
	# on ne supprime pas les folders qui n'existe plus mais il faut supprimer les associations des groupes aux folders qui n'ont plus lieux d'être
	# ce traitement ne peut pas être fait sur les differentiels, il faut un traitement complets.
	Folder->cleanAllFolder();
	if ($userLoad) {
		§SYSTEM $loadUserCommande . " all";
	}

} elsif (!$test ) {
	my @etabList = keys(%etabForLoad);
	if (@etabList && $userLoad) {
		§SYSTEM $loadUserCommande . join(" ", @etabList);
	}
}

END {
	if (! $test && -f $timestampFile) {
		§INFO "écriture des timestamps";
		my $oldFile = $timestampFile . ".old";
		rename $timestampFile, $oldFile;
		open OLD, $oldFile or §FATAL  $!, " $oldFile" ;
		open NEW, ">$timestampFile" or §FATAL $!, " " , $timestampFile;

		my %sirenInNew ;
		while (<OLD>) {
			my ($siren, $time, $nom) = split('\s*;\s*');
			# attention $nom finit par \n
			if ($siren) {
				next if $sirenInNew{$siren};
				my  $etab = Etab->getEtab($siren);
				if ($etab) {
					if ($etab->timestamp()) {
						printf NEW "%s; %s; %s\n", $siren, $etab->timestamp, $etab->name;
					} else {
						printf NEW "%s; %s; %s", $siren, $time, $nom;
					}
					$sirenInNew{$siren} = 1;
					$etab->releaseEtab();
					next;
				}
			}
			print NEW;
		}
		while (my $etab = Etab->nextEtab()) {
			printf NEW "%s; %s; %s\n", $etab->siren, $etab->timestamp, $etab->name;
		}
	}
	§LOG "-------- Stop $0 ---------\n";
}

sub flat {  # une methode pour applanir un array d'array récursivement
    return map { ref eq 'ARRAY' ? flat(@$_) : $_ } @_;
}

sub traitementRegexGroup {
	my $etabNC = shift;
	my $confGroupsList = shift;
	my $etabVariables = shift; # ne pas modifier !
	my $trace = shift;
	my @grpRegexMatches = @_;

	# §TRACE Dumper(@res);
	#§DEBUG "traitementRegexGroup :" ,Dumper($confGroupsList);
	foreach my $confGroup (@{$confGroupsList}) {

		§DEBUG Dumper($confGroup);
		my $groupFormat = $confGroup->{group};

		if ($groupFormat) {

			my $localTrace = "$trace groupe: $groupFormat;";

			$groupFormat = $etabVariables->remplace($groupFormat, $localTrace);

			my $groupNC = Group->getOrCreateGroup(sprintf($groupFormat, @grpRegexMatches), $etabNC, $suffixGroup);

			my $confFoldersList = $confGroup->{folders};

			unless ($confFoldersList) {
				$confFoldersList = [$confGroup];
			}
			
			foreach my $confFolder (@{$confFoldersList}) {
				my $folderName = $confFolder->{folder};
				if (ref($folderName) eq  'ARRAY') {
					$folderName = join "/", &flat($folderName);
				} else {
					unless ($folderName) {
						§ERROR "nom du folder non définit : $localTrace ", Dumper($confFolder);
						next; 
					}
				}
				§TRACE "avant remplace foldername = ", Dumper($folderName);
				$folderName = $etabVariables->remplace($folderName, "$localTrace folderName= $folderName; ");
				§DEBUG "apres remplace foldername = ", Dumper($folderName);
				GroupFolder->createFolder4Group(
						$etabNC,
						$folderName,
						$confFolder->{quotaF},
						$confFolder->{permF},
						$groupNC,
						@grpRegexMatches
					);
			}
			
			my $adminFolderFormat = $confGroup->{admin};
			$adminFolderFormat = $etabVariables->remplace($adminFolderFormat, "$localTrace adminFolderFormat=$adminFolderFormat; ");
			if ($adminFolderFormat) {
				GroupFolder->addGroup4AdminFolder(
						$etabNC,
						$groupNC,
						$adminFolderFormat,
						@grpRegexMatches
					);
			}
		}
	}
}

sub traitementEtabGroup {
	my $confEtab = shift;
	my $etabNCdefault = shift;
	my $allLdapGroups = shift;
    my $etabVariables = shift;
    my $trace = shift;
    
	my $regexes =  $confEtab->{regexes};

	unless ($regexes) {
		$regexes = [$confEtab];
	}

	my $etabReload = 0;
	#§DEBUG Dumper($confEtab);
	§DEBUG Dumper($regexes);
	foreach my $confRegexGroup (@{$regexes}) {
		my $regex = $confRegexGroup->{regex};
		my $confGroups = $confRegexGroup->{groups};
		my $last = $confRegexGroup->{last};
		my $uaiFormat = $confRegexGroup->{uai};
		my $lastIfMatch;
		my $lastIfNotMatch;

		my $localTrace = "$trace regex: $regex;";
		
		my $regexVariables = Variables->new($confRegexGroup);
		§DEBUG 'apres etabVariables->filtre:', Dumper($regexVariables) ;
		§INFO "REGEX = $regex";
		
		unless ($confGroups) {
			$confGroups = [$confRegexGroup];
		}
		if ($last) {
			 # dans last seulement deux terms autorisés les autres sont ignorés
			if  ($last =~ /^ifMatch$/) {
				$lastIfMatch = 1;
			} elsif ($last =~ /^ifNoMatch$/) {
				$lastIfNotMatch = 1;
			} else {
				§WARN "Ingnore last: $last";
			}
		}
		# on cherche s'il y a des declarations de variables:
		
		#s'il y a un uai on traite sur un autre etab que celui passé en parametre
		
GROUPLDAP:
		foreach my $entryGrp (@{$allLdapGroups}) {
			next unless $entryGrp;
			my $etabNC;
			my $uai;
			#§DEBUG "entryGrp=", Dumper($entryGrp);
			my $cnGroup = $entryGrp->get_value ( 'cn' );

			§DEBUG "avant regex $cnGroup ";
			if (my @res = ($cnGroup =~ /$regex/)) {
				§INFO "\tGrouper Group= $cnGroup ";
				
				if ($uaiFormat) { #si on a un uai tiré du groupe on le calcul
					$uai = sprintf($uaiFormat, @res);
					$etabNC = Etab->etabNCbyUai($uai);
					unless ($etabNC) {
						§WARN "Etab non trouvé, uaiFormat=$uaiFormat => uai = $uai";
						next GROUPLDAP ;
					}
				} else { # si pas d'uai le groupe est crée dans l'etab par défaut
					$etabNC = $etabNCdefault;
				}

				§DEBUG "regexVariables = ", Dumper($regexVariables);
				&traitementRegexGroup($etabNC,$confGroups, $regexVariables->instancie($etabVariables, @res), $localTrace, @res);
				$entryGrp = '' if $lastIfMatch;
				if ($uai) {
					$etabForLoad{$uai} = 1;
					$etabNC->timestamp($newTimeStampLdap);
				} else {
					$etabForLoad{$etabNC->siren()} = 1;
				}
				$etabReload = 1;
			} else {
				$entryGrp = '' if $lastIfNotMatch;
			}
			
		}
		
	}
	return $etabReload;
}

sub traitementOneEtab {
	my ($idEtab, $filtreLdapList, $nomEtab) = @_;

	if (!$useTimeStamp && $isEtabList && !($isEtabList=~ m/$idEtab/)) {
		§DEBUG "($idEtab non traité";
		return 0;
	}

	my $trace = " etab: $idEtab; ";
	my ($etabNC, $isUai) = Etab->readNC($idEtab);

	unless ($etabNC) {
		if ($isUai || !$nomEtab){ # on ne crééer pas les établissement scolaire (donnés par l'uai)
			§ERROR "conf avec etab inexistant $idEtab";
			return 0;
		}
		
		$etabNC = Etab->addEtab($idEtab, $nomEtab);
	}

	my $etabVariables = Variables->new(); # pour stocker les variables liées à l'établissement
	if ($isUai) {
		$etabVariables->add({'$uai', $idEtab});
	} else {
		$etabVariables->add({'$siren', $idEtab});
	}
	
	my $lastTimeStampLdap  = $etabNC->timestamp;

	unless ($lastTimeStampLdap) {
		$lastTimeStampLdap=$etabTimestamp{$idEtab};
	}

	Group->readNC($etabNC);

	my $reloadEtab = 0;
	foreach my $confFiltreLdap (@$filtreLdapList) {
		#faire la requete ldap
		my $filtreLdap =  $confFiltreLdap->{ldapFilterGroups};
		
		chomp $filtreLdap ;

		$filtreLdap=$etabVariables->remplace($filtreLdap, "$trace  $filtreLdap: ");
		
		my $localTrace = "$trace $filtreLdap: ";
		
		if ($useTimeStamp && $lastTimeStampLdap) {
			$filtreLdap = sprintf( "(&%s(modifytimestamp>=%sZ))", $filtreLdap, $lastTimeStampLdap);
		}

		§DEBUG "filtre ldap =", $filtreLdap;
		my @ldapGroups = util->searchLDAP('ou=groups', $filtreLdap, 'cn');

		§DEBUG "nb ldapGroups =", scalar @ldapGroups;
		if (@ldapGroups) {
			$reloadEtab += &traitementEtabGroup($confFiltreLdap, $etabNC, \@ldapGroups, $etabVariables, $localTrace);
			# si tout est ok on met a jour le  timestamp

			#TODO faire le traitement des utilisateurs ici car on a des groups modifiés
			$etabNC->timestamp($newTimeStampLdap);

		} else {
			§INFO "filtre Ldap ne ramenant aucun groupe: $filtreLdap";
		}
	}
	
	return $reloadEtab;
}

#return 1 si ldap rammene des groups 0 sinon
sub traitementEtab {
	my $confEtab = shift;
	my $idEtab = $confEtab->{siren};
	my $filtreLdapList = $confEtab->{ldapFilterList};
	$idEtab = $confEtab->{uai} unless $idEtab;
	
	unless ( $filtreLdapList ) {
		$filtreLdapList = [ $confEtab ];
	}
	
	if ($idEtab) {
		return  traitementOneEtab($idEtab, $filtreLdapList, $confEtab->{nom});
	}
	# pas de siren ni uai  peut-etre une regex
	my $reloadEtab;
	for my $sirenOrUai (listEtabByRegex($confEtab )) {
		$reloadEtab += traitementOneEtab($sirenOrUai, $filtreLdapList);
	}
	return $reloadEtab;
}

sub listEtabByRegex {
	my ($confEtab) = @_; 
	my $regexEtabs = $confEtab->{regexEtabs};
	my @listEtab =();
	if ($regexEtabs) {
		# cette regex va être utlisé pour recuperer les etabs du fichier all etab.
		my $etabFile =  ${util::PARAM}{'NC_DATA'}. "/$fileEtab";
		open ETABS , $etabFile or §FATAL "$! $etabFile";
		while (<ETABS>) {
			next if (/^(#|\s*$)/);
			if (/$regexEtabs/) {
				my $id = $+{'uai'};
				$id = $+{'siren'} unless $id;
				if ($id) {
					push @listEtab, $id;
				}
			}
		}
		close ETABS;
	}
	return @listEtab;
}

#util->occ("user:list");
__END__
