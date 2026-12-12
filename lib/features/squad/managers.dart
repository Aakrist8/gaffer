/// Selectable head coaches. A manager boosts team chemistry (max +15,
/// so a near-perfect base can display above 100) when starters match his
/// main club, former clubs/leagues, or nationality — see
/// `managerBonusFor` in chemistry.dart. Ids are validated by the
/// `set_manager` RPC in migration 0003; keep the lists in sync.
class GafferManager {
  const GafferManager({
    required this.id,
    required this.name,
    required this.nation,
    required this.mainClubId,
    required this.formerClubIds,
    required this.leagues,
  });

  final String id;
  final String name;
  final String nation;
  final String mainClubId;
  final List<String> formerClubIds;
  final List<String> leagues;
}

const List<GafferManager> kManagers = [
  GafferManager(
    id: 'pep',
    name: 'Guardiola',
    nation: 'Spain',
    mainClubId: 'mci',
    formerClubIds: ['bar', 'bay'],
    leagues: ['Premier League', 'La Liga', 'Bundesliga'],
  ),
  GafferManager(
    id: 'ancelotti',
    name: 'Ancelotti',
    nation: 'Italy',
    mainClubId: 'rma',
    formerClubIds: ['mil'],
    leagues: ['La Liga', 'Serie A'],
  ),
  GafferManager(
    id: 'ferguson',
    name: 'Ferguson',
    nation: 'Scotland',
    mainClubId: 'mun',
    formerClubIds: [],
    leagues: ['Premier League'],
  ),
  GafferManager(
    id: 'paisley',
    name: 'Paisley',
    nation: 'England',
    mainClubId: 'liv',
    formerClubIds: [],
    leagues: ['Premier League'],
  ),
  GafferManager(
    id: 'cruyff',
    name: 'Cruyff',
    nation: 'Netherlands',
    mainClubId: 'bar',
    formerClubIds: [],
    leagues: ['La Liga'],
  ),
  GafferManager(
    id: 'mourinho',
    name: 'Mourinho',
    nation: 'Portugal',
    mainClubId: 'int',
    formerClubIds: ['rma', 'mun'],
    leagues: ['Serie A', 'La Liga', 'Premier League'],
  ),
  GafferManager(
    id: 'hitzfeld',
    name: 'Hitzfeld',
    nation: 'Germany',
    mainClubId: 'bay',
    formerClubIds: [],
    leagues: ['Bundesliga'],
  ),
  GafferManager(
    id: 'capello',
    name: 'Capello',
    nation: 'Italy',
    mainClubId: 'mil',
    formerClubIds: ['rma'],
    leagues: ['Serie A', 'La Liga'],
  ),
  GafferManager(
    id: 'sacchi',
    name: 'Sacchi',
    nation: 'Italy',
    mainClubId: 'mil',
    formerClubIds: [],
    leagues: ['Serie A'],
  ),
  GafferManager(
    id: 'delbosque',
    name: 'Del Bosque',
    nation: 'Spain',
    mainClubId: 'rma',
    formerClubIds: [],
    leagues: ['La Liga'],
  ),
];

GafferManager? managerById(String? id) {
  if (id == null) return null;
  for (final manager in kManagers) {
    if (manager.id == id) return manager;
  }
  return null;
}
