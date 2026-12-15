-- Field-only boss drafts. These are animation-backed move names, independent
-- of level, TM ownership, learned history and the player's four input slots.
-- Lists may contain any positive number of distinct, supported moves.
local pidgeotto={name='Pidgeotto',role='Open with wind and punish an exposed approach',moves={
 'GUST','QUICK_ATTACK','SAND_ATTACK','WHIRLWIND','WING_ATTACK','AERIAL_ACE'}}
local abra={name='Abra',role='Teleport away from pressure and threaten the space it creates',moves={
 'TELEPORT','PSYCHIC','CALM_MIND','REFLECT','THIEF','SECRET_POWER'}}
local rattata={name='Rattata',role='Chase retreating targets and punish them at close range',moves={
 'QUICK_ATTACK','TAIL_WHIP','PURSUIT','FOCUS_ENERGY','ROCK_SMASH','HYPER_FANG'}}
local function bridgeTeam(dex,ace)
 return {[17]=pidgeotto,[63]=abra,[19]=rattata,[dex]=ace}
end
return {
 [332]=bridgeTeam(7,{name='Squirtle',role='Alternate water shots with a committed shell charge',moves={
  'WATER_GUN','BUBBLE','BITE','WITHDRAW','RAPID_SPIN','WATER_PULSE','BRICK_BREAK','SKULL_BASH'}}),
 [333]=bridgeTeam(1,{name='Bulbasaur',role='Seed the target and control the space in front of it',moves={
  'VINE_WHIP','LEECH_SEED','TACKLE','POISONPOWDER','RAZOR_LEAF','GROWTH','BULLET_SEED','ROCK_SMASH'}}),
 [334]=bridgeTeam(4,{name='Charmander',role='Pressure with fire and punish close approaches with its claws',moves={
  'EMBER','SCRATCH','SMOKESCREEN','METAL_CLAW','FIRE_SPIN','SCARY_FACE','BRICK_BREAK','SLASH'}}),
 [414]={ -- Brock: Geodude -> Graveler -> Onix
  [74]={name='Geodude',role='Teach positioning and the difference between guard and pressure',moves={
   'TACKLE','ROCK_THROW','DEFENSE_CURL','ROLLOUT','MAGNITUDE','ROCK_SMASH','ROCK_TOMB','PROTECT'}},
  [75]={name='Graveler',role='Heavy bruiser that forces movement before committing',moves={
   'STRENGTH','ROCK_BLAST','ROLLOUT','EARTHQUAKE','BRICK_BREAK','DEFENSE_CURL','DOUBLE_EDGE','PROTECT'}},
  [95]={name='Onix',role='Control space, pin an opening, then punish at close range',moves={
   'BIND','ROCK_TOMB','DIG','IRON_TAIL','SLAM','SCREECH','DRAGONBREATH','HARDEN'}},
 },
 [415]={ -- Misty: Staryu -> Poliwag -> Starmie
  [120]={name='Staryu',role='Ranged skirmisher with a close-range escape and measured recovery',moves={
   'WATER_GUN','WATER_PULSE','SWIFT','RAPID_SPIN','HARDEN','RECOVER','BUBBLEBEAM','LIGHT_SCREEN'}},
  [60]={name='Poliwag',role='Light pressure at range with a close-range follow-up',moves={
   'BUBBLE','WATER_GUN','DOUBLESLAP','HYPNOSIS'}},
  [121]={name='Starmie',role='Versatile ace with psychic pressure and an answer to Water types',moves={
   'WATER_PULSE','SWIFT','RAPID_SPIN','PSYCHIC','THUNDERBOLT','RECOVER','COSMIC_POWER','CONFUSE_RAY'}},
 },
 [417]={ -- Erika: Victreebel -> Tangela -> Parasect -> Exeggutor -> Vileplume
  [71]={name='Victreebel',role='Pressure at range and build toward a Stockpile release',moves={
   'STUN_SPORE','ACID','POISONPOWDER','GIGA_DRAIN','RAZOR_LEAF','VINE_WHIP','STOCKPILE','SPIT_UP'}},
  [114]={name='Tangela',role='Hold ground, bind approaching opponents and punish them up close',moves={
   'POISONPOWDER','CONSTRICT','INGRAIN','GIGA_DRAIN','BIND','SLAM','BULLET_SEED','ROCK_SMASH'}},
  [47]={name='Parasect',role='Threaten sleep at close range and burrow after retreating opponents',moves={
   'SPORE','SLASH','LEECH_LIFE','DIG','AERIAL_ACE','ROCK_SMASH','BULLET_SEED','GROWTH'}},
  [103]={name='Exeggutor',role='Control firing lanes with seeds and punish approaches with Stomp',moves={
   'BARRAGE','LEECH_SEED','PSYCHIC','REFLECT','STOMP','UPROAR','STRENGTH','BULLET_SEED'}},
  [45]={name='Vileplume',role='Create an opening with powder, then punish with petals or a charged beam',moves={
   'SLEEP_POWDER','ACID','STUN_SPORE','GIGA_DRAIN','PETAL_DANCE','CUT','AROMATHERAPY','SOLARBEAM'}},
 },
 [416]={ -- Lt. Surge: Voltorb -> Pikachu -> Electabuzz -> Jolteon -> Raichu
  [100]={name='Voltorb',role='Screen, disrupt and chip bulky opponents from range',moves={
   'SPARK','SHOCK_WAVE','LIGHT_SCREEN','ROLLOUT','THIEF','SCREECH','CHARGE','SONICBOOM'}},
  [25]={name='Pikachu',role='Feint with doubles and punish pursuit with a tail strike',moves={
   'THUNDERSHOCK','QUICK_ATTACK','THUNDER_WAVE','DOUBLE_TEAM','SHOCK_WAVE','FLASH','DIG','IRON_TAIL'}},
  [125]={name='Electabuzz',role='Box at close range and use Psychic or Swift when opponents retreat',moves={
   'THUNDERPUNCH','QUICK_ATTACK','LIGHT_SCREEN','SCREECH','SWIFT','PSYCHIC','THUNDERBOLT','BRICK_BREAK'}},
  [135]={name='Jolteon',role='Kite with missiles, then kick or burrow when chased',moves={
   'PIN_MISSILE','AGILITY','THUNDERBOLT','SAND_ATTACK','QUICK_ATTACK','ROAR','DIG','DOUBLE_KICK'}},
  [26]={name='Raichu',role='Set rain for Thunder and mix in heavy physical finishers',moves={
   'SHOCK_WAVE','QUICK_ATTACK','RAIN_DANCE','THUNDER','SLAM','DOUBLE_TEAM','BRICK_BREAK','IRON_TAIL'}},
 },
 [418]={ -- Koga: Koffing -> Muk -> Koffing -> Arbok -> Venomoth -> Weezing
  [109]={name='Koffing',role='Open with smoke, poison and quick close-range attacks',moves={
   'SMOG','SMOKESCREEN','TACKLE','SLUDGE','TAUNT','SHOCK_WAVE','THIEF','TOXIC'},
   -- The second Koffing clears buffs and threatens a retreat with ranged coverage.
   slotMoves={[3]={'HAZE','SLUDGE_BOMB','DOUBLE_TEAM','SHADOW_BALL','FLAMETHROWER','TACKLE','TORMENT','SMOG'}}},
  [89]={name='Muk',role='Wall off retreats and force a fight at close range',moves={
   'SLUDGE','ACID_ARMOR','BRICK_BREAK','ROCK_TOMB','STRENGTH','POISON_GAS','GIGA_DRAIN','DIG'}},
  [24]={name='Arbok',role='Catch an opponent with Glare or Wrap and punish the opening',moves={
   'GLARE','WRAP','BITE','DIG','IRON_TAIL','ACID','ROCK_SLIDE','GIGA_DRAIN'}},
  [49]={name='Venomoth',role='Disrupt with powder and alternate wind and psychic attacks',moves={
   'SILVER_WIND','PSYBEAM','SLEEP_POWDER','GUST','LEECH_LIFE','GIGA_DRAIN','AERIAL_ACE','DISABLE'}},
  [110]={name='Weezing',role='Apply Toxic, clear enemy buffs and punish predictable approaches',moves={
   'TOXIC','SLUDGE_BOMB','HAZE','FLAMETHROWER','THUNDERBOLT','SHADOW_BALL','TACKLE','PROTECT'}},
 },
}
