-- Wolf: a spare file (Update 80.1). The game reads the addon's file list only when it starts, so a new file makes
-- every player restart the game to update. These empty slots are in the list already: new code goes in here, and an
-- update needs only a /reload. Fill them in order; when they run low, add a fresh set in an update that already
-- needs a restart.
local _, FT = ...

-- (Update 81, the turn-ins study of 1 December) reputation turn-ins as counted demand: what a turn-in takes and for
-- whom. Only what can be traded counts (Forever binds its motes, beads, ears and the owl statuette to the player).
-- { item, per (items a turn-in), rep (a turn-in, Classic's where Forever's aren't published), who, note }
FT.REP_TURNINS = {
    { 14047, 20, 75, "Every capital city", "repeatable from level 50" },
    { 14047, 20, 50, "Windshapers / High Order", "Forever's Skyborne factions, level 50+" },
    { 11370, 10, 75, "Thorium Brotherhood", "repeatable" },
    { 18945, 4, 25, "Thorium Brotherhood", "to Honored" },
    { 17010, 1, 500, "Thorium Brotherhood", "Fiery Core" },
    { 17011, 1, 500, "Thorium Brotherhood", "Lava Core" },
    { 11382, 1, 500, "Thorium Brotherhood", "Blood of the Mountain" },
    { 17012, 2, 350, "Thorium Brotherhood", "Core Leather" },
    { 254432, 5, 750, "Gelkis / Magram centaurs", "Forever's totems: 12 recipes and level-35 weapons" },
    { 21377, 5, 50, "Timbermaw Hold", "Deadwood Headdress Feathers" },
    { 21383, 5, 50, "Timbermaw Hold", "Winterfall Spirit Beads" },
}

-- Forever's Craftsman's Writs: each writ (tradeable, sold on the auction house) is an order for the crafted item it
-- names - whoever holds one must deliver that item to the Azeroth Commerce Authority / Durotar Supply and Logistics
-- (75 or 125 reputation). { [writ] = the item it asks for }
FT.WRITS = {
    [264011]=3391,[264012]=3383,[264013]=3385,[264014]=6048,[264015]=5634,[264016]=3390,[264017]=3388,[264018]=8951,
    [264019]=5996,[264020]=5540,[264021]=11128,[264022]=5541,[264023]=15869,[264024]=3491,[264025]=2865,
    [264026]=3485,[264027]=3848,[264028]=3484,[264029]=5507,[264030]=4384,[264031]=4383,[264032]=4381,[264033]=6712,
    [264034]=4373,[264035]=7506,[264036]=4380,[264037]=8069,[264038]=18662,[264039]=5958,[264040]=7349,
    [264041]=2317,[264042]=7358,[264043]=7371,[264044]=4252,[264045]=4254,[264046]=7284,[264047]=5766,[264048]=6263,
    [264049]=7048,[264050]=4245,[264051]=4317,[264052]=4313,[264053]=10048,[264054]=6264,[264055]=4321,
    [264056]=6050,[264057]=3823,[264058]=4623,[264059]=6052,[264060]=10592,[264061]=5633,[264062]=3827,
    [264063]=6049,[264064]=3824,[264065]=9061,[264066]=8949,[264067]=9144,[264068]=7922,[264069]=9060,[264070]=6041,
    [264071]=7928,[264072]=7942,[264073]=3853,[264074]=3837,[264075]=7964,[264076]=7943,[264077]=11144,
    [264078]=9366,[264079]=7941,[264080]=4396,[264081]=4392,[264082]=4393,[264083]=4395,[264084]=10501,
    [264085]=10560,[264086]=4852,[264087]=10500,[264088]=10514,[264089]=10498,[264090]=11590,[264091]=16005,
    [264092]=8174,[264093]=5965,[264094]=7378,[264095]=8214,[264096]=8210,[264097]=8217,[264098]=7391,[264099]=8192,
    [264100]=8201,[264101]=8200,[264102]=8189,[264103]=8218,[264104]=10050,[264105]=10023,[264106]=7063,
    [264107]=10004,[264108]=22246,[264109]=4329,[264110]=9998,[264111]=10009,[264112]=10052,[264113]=10008,
    [264114]=10042,[264115]=7061,[264116]=9224,[264117]=12190,[264118]=13457,[264119]=9233,[264120]=9088,
    [264121]=13513,[264122]=3387,[264123]=18253,[264124]=246948,[264125]=12417,[264126]=12416,[264127]=7929,
    [264128]=7969,[264129]=12422,[264130]=20549,[264131]=12775,[264132]=15872,[264133]=7947,[264134]=16023,
    [264135]=10504,[264136]=15996,[264137]=18645,[264138]=18587,[264139]=18232,[264140]=18631,[264141]=10548,
    [264142]=21277,[264143]=15087,[264144]=18258,[264145]=15053,[264146]=15094,[264147]=15084,[264148]=15075,
    [264149]=15080,[264150]=15092,[264151]=15071,[264152]=14130,[264153]=14046,[264154]=13864,[264155]=10036,
    [264156]=14108,[264157]=22251,[264158]=10025,[264159]=14141,[264160]=21340,
}
