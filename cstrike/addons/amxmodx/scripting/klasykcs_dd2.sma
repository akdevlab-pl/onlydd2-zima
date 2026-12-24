/*
 * KlasykCS.pl - Wladcy stref DD2 i Ksiega rekordow
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * Wladcy stref: mapa de_dust2 jest podzielona na strefy (Long A, Bombsite A,
 * Short A, Mid, Bombsite B, Tunele, T Spawn, CT Spawn). Fragi liczone sa w
 * strefie, w ktorej stal zabojca. Gracz z najwieksza liczba fragow w strefie
 * w danym tygodniu nosi jej tytul (np. "Krol Longa"). Tydzien: pon 00:00 - nd 24:00.
 * Dopoki w nowym tygodniu nikt nie zdobedzie minimum fragow, tytul zostaje
 * u zwyciezcy poprzedniego tygodnia.
 *
 * Ksiega rekordow: najszybszy plant, najszybszy ace, najdluzsza seria fragow,
 * najwiecej fragow w rundzie, najwiekszy clutch, najdalszy frag, HS z rzedu.
 *
 * Komendy: /strefy /wladcy, /strefa, /rekordy
 * Admin (ADMIN_RCON): amx_dd2_pos, amx_rekordy_reset <numer|all>
 *
 * Wymaga: AMX Mod X 1.10, moduly: cstrike, csx, fakemeta, nvault
 */

#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <csx>
#include <fakemeta>
#include <nvault>

#define PLUGIN  "KlasykCS DD2"
#define VERSION "1.3"
#define AUTHOR  "AK-DeVLab"

#define TAG "^4[KlasykCS]^1"

/* ---------------- Strefy ---------------- */

enum
{
	Z_LONG = 0,
	Z_A,
	Z_SHORT,
	Z_MID,
	Z_B,
	Z_TUNELE,
	Z_TSPAWN,
	Z_CT,
	ZONES
};

new const g_ZoneName[ZONES][] = {
	"Long A", "Bombsite A", "Short A", "Mid", "Bombsite B", "Tunele", "T Spawn", "CT Spawn"
};

new const g_ZoneTitle[ZONES][] = {
	"Król Longa", "Strażnik A", "Władca Shorta", "Władca Mida",
	"Strażnik B", "Pan Tuneli", "Pogromca T Spawnu", "Obrońca CT"
};

// prostokaty na de_dust2 (x1, y1, x2, y2), sprawdzane po kolei - wygrywa pierwszy pasujacy
new const g_Box[][5] = {
	{ Z_A,       518,  2041, 1718, 3134 },
	{ Z_LONG,   1292,   -66, 1825, 2041 },
	{ Z_LONG,    465,  -439, 1292, 1268 },
	{ Z_SHORT,   225,  1348,  518, 2788 },
	{ Z_SHORT,   -95,  1348,  225, 1721 },
	{ Z_MID,    -575,    94,  -68, 1694 },
	{ Z_B,     -2271,  1561, -1322, 3348 },
	{ Z_TUNELE,-2271,   628,  -522, 1588 },
	{ Z_TUNELE,-2271,    94,  -948,  628 },
	{ Z_TSPAWN,-2271, -1186,   492,  521 },
	{ Z_CT,    -1322,  1641,   278, 2814 }
};

/* ---------------- Rekordy ---------------- */

enum
{
	R_PLANT = 0,
	R_ACE,
	R_STREAK,
	R_ROUND,
	R_CLUTCH,
	R_DIST,
	R_HSROW,
	RECORDS
};

new const g_RecName[RECORDS][] = {
	"Najszybszy plant", "Najszybszy ace", "Najdłuższa seria fragów", "Najwięcej fragów w rundzie",
	"Największy clutch", "Najdalszy frag", "Najwięcej HS z rzędu"
};

// true = mniejsza wartosc jest lepsza
new const bool:g_RecLower[RECORDS] = { true, true, false, false, false, false, false };

new g_RecValue[RECORDS], g_RecName2[RECORDS][32], g_RecKey[RECORDS][64], g_RecDate[RECORDS][16];
new bool:g_RecSet[RECORDS];
new g_RecLive[RECORDS];   // gracz, ktory juz dostal ogloszenie (serie liczone na zywo)

/* ---------------- Gracze ---------------- */

new g_Key[33][64];
new bool:g_Loaded[33];
new g_WeekKills[33][ZONES];
new g_Streak[33], g_HsRow[33], g_RoundKills[33];

/* ---------------- Tydzien / liderzy ---------------- */

new g_Week;
new g_LeadCount[ZONES], g_LeadKey[ZONES][64], g_LeadName[ZONES][32];
new g_PrevCount[ZONES], g_PrevKey[ZONES][64], g_PrevName[ZONES][32];

/* ---------------- Runda ---------------- */

new Float:g_RoundStart;
new bool:g_RoundLive;
new g_EnemiesAtStart[3];        // [1] = TT na starcie, [2] = CT na starcie
new g_ClutchPlayer[3], g_ClutchVs[3];
new g_RoundNum;

new bool:g_IsDust2;
new Float:g_Shift[3];           // przesuniecie mapy wzgledem de_dust2
new g_VaultZ, g_VaultR;
new g_MaxPlayers, g_HudSync, g_FwZoneKill;

new cvMinPlayers, cvTitleMin, cvAdRounds, cvAnnounceClutch;

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvMinPlayers     = register_cvar("klasyk_dd2_min_players", "4");
	cvTitleMin       = register_cvar("klasyk_dd2_title_min", "3");
	cvAdRounds       = register_cvar("klasyk_dd2_ad_rounds", "5");
	cvAnnounceClutch = register_cvar("klasyk_dd2_clutch_msg", "2");

	register_event("DeathMsg", "ev_DeathMsg", "a");
	register_logevent("ev_RoundStart", 2, "1=Round_Start");
	register_event("SendAudio", "ev_TerWin", "a", "2&%!MRAD_terwin");
	register_event("SendAudio", "ev_CtWin", "a", "2&%!MRAD_ctwin");

	register_clcmd("say /strefy", "cmd_Zones");
	register_clcmd("say /wladcy", "cmd_Zones");
	register_clcmd("say /władcy", "cmd_Zones");
	register_clcmd("say /strefa", "cmd_MyZone");
	register_clcmd("say /rekordy", "cmd_Records");
	register_clcmd("say /rekord", "cmd_Records");
	register_clcmd("say_team /strefy", "cmd_Zones");
	register_clcmd("say_team /rekordy", "cmd_Records");

	register_concmd("amx_dd2_pos", "cmd_Pos", ADMIN_RCON, "- pokazuje pozycje i strefe");
	register_concmd("amx_rekordy_reset", "cmd_RecReset", ADMIN_RCON, "<numer 1-7 | all> - kasuje rekord");

	g_MaxPlayers = get_maxplayers();
	g_HudSync = CreateHudSyncObj();

	// klasyk_zone_kill(killer, victim, zone) - frag zaliczony w strefie
	g_FwZoneKill = CreateMultiForward("klasyk_zone_kill", ET_IGNORE, FP_CELL, FP_CELL, FP_CELL);

	new map[32];
	get_mapname(map, charsmax(map));
	g_IsDust2 = bool:equali(map, "de_dust2");
	if (equali(map, "de_dust2_snow"))
	{
		// ten sam uklad co de_dust2, ale cala mapa stoi w innym miejscu
		g_IsDust2 = true;
		g_Shift[0] = 448.0;
		g_Shift[1] = -1248.0;
		g_Shift[2] = -448.0;
	}
}

public plugin_cfg()
{
	g_VaultZ = nvault_open("klasykcs_strefy");
	g_VaultR = nvault_open("klasykcs_rekordy");
	if (g_VaultZ == INVALID_HANDLE || g_VaultR == INVALID_HANDLE)
		set_fail_state("Nie mozna otworzyc nvault klasykcs_strefy / klasykcs_rekordy");

	// stare wpisy tygodniowe (ponad 3 tygodnie) nie sa juz potrzebne
	nvault_prune(g_VaultZ, 0, get_systime() - 21 * 86400);

	g_Week = current_week();
	load_leaders();
	load_records();
}

public plugin_end()
{
	if (g_VaultZ != INVALID_HANDLE) nvault_close(g_VaultZ);
	if (g_VaultR != INVALID_HANDLE) nvault_close(g_VaultR);
}

public plugin_natives()
{
	register_library("klasykcs_dd2");
	register_native("klasyk_get_zone_title", "native_get_zone_title");
	register_native("klasyk_get_zone_leader", "native_get_zone_leader");
	register_native("klasyk_get_zone_name", "native_get_zone_name");
}

// klasyk_get_zone_title(id, output[], len) - zwraca 1, gdy gracz ma tytul strefy
public native_get_zone_title(plugin, params)
{
	new id = get_param(1);
	if (id < 1 || id > 32 || !g_Loaded[id]) return 0;

	new z = player_title(id);
	if (z < 0) return 0;

	set_string(2, g_ZoneTitle[z], get_param(3));
	return 1;
}

// klasyk_get_zone_name(zone, output[], len) - zwraca 0, gdy nie ma takiej strefy
public native_get_zone_name(plugin, params)
{
	new z = get_param(1);
	if (z < 0 || z >= ZONES) return 0;
	set_string(2, g_ZoneName[z], get_param(3));
	return 1;
}

// klasyk_get_zone_leader(zone, name[], len, &last) - fragi gracza z tytulem strefy, 0 = tytul wolny
// last = 1, gdy tytul zostal z zeszlego tygodnia
public native_get_zone_leader(plugin, params)
{
	new z = get_param(1);
	if (z < 0 || z >= ZONES) return 0;

	new minKills = get_pcvar_num(cvTitleMin);
	if (g_LeadCount[z] >= minKills)
	{
		set_string(2, g_LeadName[z], get_param(3));
		set_param_byref(4, 0);
		return g_LeadCount[z];
	}
	if (g_PrevCount[z] >= minKills)
	{
		set_string(2, g_PrevName[z], get_param(3));
		set_param_byref(4, 1);
		return g_PrevCount[z];
	}
	return 0;
}

/* ---------------- Tydzien ---------------- */

// numer tygodnia liczony od poniedzialku 00:00 czasu polskiego (CET)
current_week()
{
	return (get_systime() + 3600 - 345600) / 604800;
}

check_week()
{
	new w = current_week();
	if (w == g_Week) return;

	g_Week = w;
	load_leaders();
	for (new id = 1; id <= g_MaxPlayers; id++)
		if (g_Loaded[id]) load_player(id);

	client_print_color(0, print_team_default, "%s Nowy tydzień walki o strefy DD2! Tytuły zostają u zwycięzców, dopóki ktoś ich nie przejmie. ^4/strefy", TAG);
}

load_leaders()
{
	for (new z = 0; z < ZONES; z++)
	{
		read_leader(g_Week, z, g_LeadCount[z], g_LeadKey[z], g_LeadName[z]);
		read_leader(g_Week - 1, z, g_PrevCount[z], g_PrevKey[z], g_PrevName[z]);
	}
}

read_leader(week, z, &count, key[64], name[32])
{
	new vkey[32], data[160], ts;
	formatex(vkey, charsmax(vkey), "L%d:%d", week, z);
	count = 0;
	key[0] = name[0] = 0;

	if (!nvault_lookup(g_VaultZ, vkey, data, charsmax(data), ts)) return;

	new num[12];
	parse(data, num, charsmax(num), key, 63, name, 31);
	count = str_to_num(num);
}

save_leader(z)
{
	new vkey[32], data[160];
	formatex(vkey, charsmax(vkey), "L%d:%d", g_Week, z);
	formatex(data, charsmax(data), "%d ^"%s^" ^"%s^"", g_LeadCount[z], g_LeadKey[z], g_LeadName[z]);
	nvault_set(g_VaultZ, vkey, data);
}

// strefa, ktorej tytul nosi gracz (najwiecej fragow), lub -1
player_title(id)
{
	new best = -1, bestCount = 0, minKills = get_pcvar_num(cvTitleMin);

	for (new z = 0; z < ZONES; z++)
	{
		new cnt;
		if (g_LeadCount[z] >= minKills)
		{
			if (!equal(g_LeadKey[z], g_Key[id])) continue;
			cnt = g_LeadCount[z];
		}
		else
		{
			if (g_PrevCount[z] < minKills || !equal(g_PrevKey[z], g_Key[id])) continue;
			cnt = g_PrevCount[z];
		}
		if (cnt > bestCount)
		{
			best = z;
			bestCount = cnt;
		}
	}
	return best;
}

/* ---------------- Gracze ---------------- */

public client_authorized(id)
{
	reset_player(id);
	if (is_user_bot(id) || is_user_hltv(id)) return;

	build_key(id);
	load_player(id);
}

public client_disconnected(id)
{
	for (new r = 0; r < RECORDS; r++)
		if (g_RecLive[r] == id) g_RecLive[r] = 0;
	reset_player(id);
}

public client_infochanged(id)
{
	if (!is_user_connected(id) || !g_Loaded[id] || !equal(g_Key[id], "#", 1)) return;

	new newName[32], oldName[32];
	get_user_info(id, "name", newName, charsmax(newName));
	get_user_name(id, oldName, charsmax(oldName));
	if (!equal(newName, oldName))
	{
		formatex(g_Key[id], charsmax(g_Key[]), "#%s", newName);
		load_player(id);
	}
}

reset_player(id)
{
	g_Loaded[id] = false;
	g_Key[id][0] = 0;
	g_Streak[id] = g_HsRow[id] = g_RoundKills[id] = 0;
	for (new z = 0; z < ZONES; z++) g_WeekKills[id][z] = 0;
}

build_key(id)
{
	new authid[64];
	get_user_authid(id, authid, charsmax(authid));

	if (containi(authid, "STEAM_ID_LAN") != -1 || containi(authid, "VALVE_ID_LAN") != -1
		|| containi(authid, "PENDING") != -1 || containi(authid, "UNKNOWN") != -1 || !authid[0])
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		formatex(g_Key[id], charsmax(g_Key[]), "#%s", name);
	}
	else
	{
		copy(g_Key[id], charsmax(g_Key[]), authid);
	}
}

load_player(id)
{
	new vkey[96];
	for (new z = 0; z < ZONES; z++)
	{
		formatex(vkey, charsmax(vkey), "W%d:%d:%s", g_Week, z, g_Key[id]);
		g_WeekKills[id][z] = nvault_get(g_VaultZ, vkey);
	}
	g_Loaded[id] = true;
}

/* ---------------- Pomocnicze ---------------- */

bool:enough_players()
{
	new n = 0;
	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (!is_user_connected(i) || is_user_bot(i) || is_user_hltv(i)) continue;
		new CsTeams:t = cs_get_user_team(i);
		if (t == CS_TEAM_T || t == CS_TEAM_CT) n++;
	}
	return n >= get_pcvar_num(cvMinPlayers);
}

get_zone(id)
{
	if (!g_IsDust2) return -1;

	new Float:o[3];
	pev(id, pev_origin, o);
	return zone_at(o);
}

zone_at(const Float:pos[3])
{
	new Float:o[2];
	o[0] = pos[0] - g_Shift[0];
	o[1] = pos[1] - g_Shift[1];
	for (new i = 0; i < sizeof g_Box; i++)
	{
		if (o[0] >= float(g_Box[i][1]) && o[0] <= float(g_Box[i][3])
			&& o[1] >= float(g_Box[i][2]) && o[1] <= float(g_Box[i][4]))
			return g_Box[i][0];
	}
	return -1;
}

count_alive(CsTeams:team, skip = 0)
{
	new n = 0;
	for (new i = 1; i <= g_MaxPlayers; i++)
		if (i != skip && is_user_alive(i) && cs_get_user_team(i) == team) n++;
	return n;
}

frag_word(n)
{
	new w[8];
	if (n == 1) copy(w, charsmax(w), "frag");
	else if (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 10 || n % 100 >= 20)) copy(w, charsmax(w), "fragi");
	else copy(w, charsmax(w), "fragów");
	return w;
}

html_escape(str[], len)
{
	replace_all(str, len, "&", "&amp;");
	replace_all(str, len, "<", "&lt;");
	replace_all(str, len, ">", "&gt;");
}

/* ---------------- Fragi ---------------- */

public ev_DeathMsg()
{
	new killer = read_data(1);
	new victim = read_data(2);
	new hs = read_data(3);
	new weapon[24];
	read_data(4, weapon, charsmax(weapon));

	if (victim < 1 || victim > g_MaxPlayers) return;

	// koniec serii ofiary
	g_Streak[victim] = 0;
	g_HsRow[victim] = 0;
	if (g_RecLive[R_STREAK] == victim) g_RecLive[R_STREAK] = 0;
	if (g_RecLive[R_HSROW] == victim) g_RecLive[R_HSROW] = 0;

	check_clutch_start(victim);

	if (killer < 1 || killer > g_MaxPlayers || killer == victim || !is_user_connected(killer)) return;

	new CsTeams:kt = cs_get_user_team(killer);
	if (kt == cs_get_user_team(victim)) return;

	g_Streak[killer]++;
	g_RoundKills[killer]++;
	if (hs) g_HsRow[killer]++;
	else
	{
		g_HsRow[killer] = 0;
		if (g_RecLive[R_HSROW] == killer) g_RecLive[R_HSROW] = 0;
	}

	if (!g_Loaded[killer] || !enough_players()) return;

	check_week();

	// strefa
	new z = get_zone(killer);
	if (z >= 0)
	{
		add_zone_kill(killer, z);
		new ret;
		ExecuteForward(g_FwZoneKill, ret, killer, victim, z);
	}

	// rekordy
	try_record(R_STREAK, killer, g_Streak[killer]);
	try_record(R_ROUND, killer, g_RoundKills[killer]);
	if (g_HsRow[killer] >= 2) try_record(R_HSROW, killer, g_HsRow[killer]);

	if (!equal(weapon, "grenade"))
	{
		new Float:a[3], Float:b[3];
		pev(killer, pev_origin, a);
		pev(victim, pev_origin, b);
		// jednostki HL -> centymetry (1 jednostka = 1 cal = 2,54 cm)
		new cm = floatround(get_distance_f(a, b) * 2.54);
		try_record(R_DIST, killer, cm);
	}

	// ace: zabojca wybil cala druzyne przeciwnika (min. 5 graczy)
	new enemyTeam = (kt == CS_TEAM_T) ? 2 : 1;
	new enemies = g_EnemiesAtStart[enemyTeam];
	if (g_RoundLive && enemies >= 5 && g_RoundKills[killer] >= enemies
		&& count_alive(enemyTeam == 1 ? CS_TEAM_T : CS_TEAM_CT, victim) == 0)
	{
		new name[32];
		get_user_name(killer, name, charsmax(name));
		client_print_color(0, killer, "%s ^3%s^1 zrobił ^4ACE^1! Cała drużyna przeciwnika padła z jego ręki.", TAG, name);
		try_record(R_ACE, killer, floatround((get_gametime() - g_RoundStart) * 10.0));
	}
}

add_zone_kill(id, z)
{
	g_WeekKills[id][z]++;

	new vkey[96], val[12];
	formatex(vkey, charsmax(vkey), "W%d:%d:%s", g_Week, z, g_Key[id]);
	num_to_str(g_WeekKills[id][z], val, charsmax(val));
	nvault_set(g_VaultZ, vkey, val);

	new cnt = g_WeekKills[id][z];
	new name[32];
	get_user_name(id, name, charsmax(name));

	if (equal(g_LeadKey[z], g_Key[id]))
	{
		g_LeadCount[z] = cnt;
		copy(g_LeadName[z], charsmax(g_LeadName[]), name);
		save_leader(z);
		if (cnt == get_pcvar_num(cvTitleMin))
			announce_title(id, z, name, cnt);
		return;
	}

	if (cnt <= g_LeadCount[z]) return;

	g_LeadCount[z] = cnt;
	copy(g_LeadKey[z], charsmax(g_LeadKey[]), g_Key[id]);
	copy(g_LeadName[z], charsmax(g_LeadName[]), name);
	save_leader(z);

	if (cnt >= get_pcvar_num(cvTitleMin))
		announce_title(id, z, name, cnt);
}

announce_title(id, z, const name[], cnt)
{
	client_print_color(0, id, "%s ^3%s^1 przejmuje tytuł ^4%s^1 (%d %s na %s w tym tygodniu).",
		TAG, name, g_ZoneTitle[z], cnt, frag_word(cnt), g_ZoneName[z]);
}

/* ---------------- Clutch ---------------- */

check_clutch_start(victim)
{
	if (!g_RoundLive) return;

	new CsTeams:vt = cs_get_user_team(victim);
	if (vt != CS_TEAM_T && vt != CS_TEAM_CT) return;

	new t = _:vt;
	if (g_ClutchPlayer[t]) return;

	// ofiare pomijamy, bo w chwili DeathMsg moze jeszcze liczyc sie jako zywa
	new alive = 0, last = 0;
	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (i == victim || !is_user_alive(i) || cs_get_user_team(i) != vt) continue;
		alive++;
		last = i;
	}
	if (alive != 1) return;

	new CsTeams:et = (vt == CS_TEAM_T) ? CS_TEAM_CT : CS_TEAM_T;
	new vs = count_alive(et);
	if (vs < 2) return;

	g_ClutchPlayer[t] = last;
	g_ClutchVs[t] = vs;
}

public ev_TerWin() round_won(1);
public ev_CtWin()  round_won(2);

round_won(t)
{
	if (!g_RoundLive) return;
	g_RoundLive = false;

	new id = g_ClutchPlayer[t];
	if (!id || !is_user_connected(id)) return;

	new vs = g_ClutchVs[t];
	if (vs >= get_pcvar_num(cvAnnounceClutch))
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		client_print_color(0, id, "%s ^3%s^1 wygrywa ^4clutch 1v%d^1!", TAG, name, vs);
	}

	if (g_Loaded[id] && enough_players())
		try_record(R_CLUTCH, id, vs);
}

/* ---------------- Runda ---------------- */

public ev_RoundStart()
{
	g_RoundStart = get_gametime();
	g_RoundLive = true;
	g_RoundNum++;

	g_EnemiesAtStart[1] = count_alive(CS_TEAM_T);
	g_EnemiesAtStart[2] = count_alive(CS_TEAM_CT);
	g_ClutchPlayer[1] = g_ClutchPlayer[2] = 0;
	g_ClutchVs[1] = g_ClutchVs[2] = 0;

	for (new i = 1; i <= g_MaxPlayers; i++) g_RoundKills[i] = 0;
	g_RecLive[R_ROUND] = 0;

	if (g_RoundNum == 1)
		set_task(3.0, "task_ShowBook");
	else
	{
		new every = get_pcvar_num(cvAdRounds);
		if (every > 0 && g_RoundNum % every == 0) show_random_record();
	}
}

public bomb_planted(planter)
{
	if (!g_RoundLive || planter < 1 || planter > g_MaxPlayers || !g_Loaded[planter] || !enough_players()) return;
	try_record(R_PLANT, planter, floatround((get_gametime() - g_RoundStart) * 10.0));
}

/* ---------------- Ksiega rekordow ---------------- */

load_records()
{
	new vkey[8], data[160], ts, num[12];
	for (new r = 0; r < RECORDS; r++)
	{
		g_RecSet[r] = false;
		formatex(vkey, charsmax(vkey), "R%d", r);
		if (!nvault_lookup(g_VaultR, vkey, data, charsmax(data), ts)) continue;

		parse(data, num, charsmax(num), g_RecKey[r], charsmax(g_RecKey[]), g_RecName2[r], charsmax(g_RecName2[]), g_RecDate[r], charsmax(g_RecDate[]));
		g_RecValue[r] = str_to_num(num);
		g_RecSet[r] = true;
	}
}

save_record(r)
{
	new vkey[8], data[160];
	formatex(vkey, charsmax(vkey), "R%d", r);
	formatex(data, charsmax(data), "%d ^"%s^" ^"%s^" ^"%s^"", g_RecValue[r], g_RecKey[r], g_RecName2[r], g_RecDate[r]);
	nvault_set(g_VaultR, vkey, data);
}

format_rec(r, value, out[], len)
{
	switch (r)
	{
		case R_PLANT, R_ACE: formatex(out, len, "%d,%d s", value / 10, value % 10);
		case R_STREAK, R_ROUND: formatex(out, len, "%d %s", value, frag_word(value));
		case R_CLUTCH: formatex(out, len, "1v%d", value);
		case R_DIST: formatex(out, len, "%d,%d m", value / 100, (value % 100) / 10);
		case R_HSROW: formatex(out, len, "%d HS", value);
	}
}

try_record(r, id, value)
{
	if (value <= 0) return;

	if (g_RecSet[r])
	{
		if (g_RecLower[r] ? (value >= g_RecValue[r]) : (value <= g_RecValue[r])) return;
	}

	new name[32];
	get_user_name(id, name, charsmax(name));

	// serie liczone na zywo: ogloszenie tylko raz, potem cicha aktualizacja
	new bool:silent = (g_RecLive[r] == id && equal(g_RecKey[r], g_Key[id]));

	new oldTxt[24], oldName[32], bool:hadOld = g_RecSet[r];
	if (hadOld)
	{
		format_rec(r, g_RecValue[r], oldTxt, charsmax(oldTxt));
		copy(oldName, charsmax(oldName), g_RecName2[r]);
	}

	g_RecValue[r] = value;
	g_RecSet[r] = true;
	copy(g_RecKey[r], charsmax(g_RecKey[]), g_Key[id]);
	copy(g_RecName2[r], charsmax(g_RecName2[]), name);
	format_time(g_RecDate[r], charsmax(g_RecDate[]), "%d.%m.%Y");
	save_record(r);

	if (silent) return;

	if (r == R_STREAK || r == R_ROUND || r == R_HSROW) g_RecLive[r] = id;

	new txt[24];
	format_rec(r, value, txt, charsmax(txt));

	if (hadOld)
		client_print_color(0, id, "%s ^4NOWY REKORD SERWERA!^1 %s: ^3%s^1 (^4%s^1). Poprzedni: %s, %s.", TAG, g_RecName[r], name, txt, oldTxt, oldName);
	else
		client_print_color(0, id, "%s ^4NOWY REKORD SERWERA!^1 %s: ^3%s^1 (^4%s^1).", TAG, g_RecName[r], name, txt);

	client_cmd(0, "spk ^"events/task_complete^"");
}

public task_ShowBook()
{
	new hud[512], len, txt[24], any = 0;
	len = formatex(hud, charsmax(hud), "KSIĘGA REKORDÓW DD2^n^n");
	for (new r = 0; r < RECORDS; r++)
	{
		if (!g_RecSet[r]) continue;
		format_rec(r, g_RecValue[r], txt, charsmax(txt));
		len += formatex(hud[len], charsmax(hud) - len, "%s: %s (%s)^n", g_RecName[r], txt, g_RecName2[r]);
		any++;
	}
	if (!any)
		len += formatex(hud[len], charsmax(hud) - len, "Księga jest pusta. Zapisz się w niej jako pierwszy!^n");
	formatex(hud[len], charsmax(hud) - len, "^nWpisz /rekordy albo /strefy");

	set_hudmessage(230, 190, 90, 0.02, 0.30, 0, 0.0, 9.0, 0.5, 1.0, -1);
	ShowSyncHudMsg(0, g_HudSync, "%s", hud);
}

show_random_record()
{
	new list[RECORDS], n = 0;
	for (new r = 0; r < RECORDS; r++)
		if (g_RecSet[r]) list[n++] = r;

	if (!n)
	{
		client_print_color(0, print_team_default, "%s Księga rekordów DD2 czeka na pierwsze wpisy! ^4/rekordy", TAG);
		return;
	}

	new r = list[random(n)], txt[24];
	format_rec(r, g_RecValue[r], txt, charsmax(txt));
	client_print_color(0, print_team_default, "%s Rekord serwera - %s: ^4%s^1 (^3%s^1, %s). Pobijesz? ^4/rekordy", TAG, g_RecName[r], txt, g_RecName2[r], g_RecDate[r]);
}

/* ---------------- Komendy ---------------- */

#define MOTD_STYLE "<html><head><meta charset=^"utf-8^"><style>body{background:#14161a;color:#e8dcc0;font-family:Verdana;font-size:12px}h3{color:#e0b050;margin:6px 0}th{color:#e0b050;text-align:left}td,th{padding:3px 8px}tr:nth-child(even){background:#1d2026}.m{color:#8f8}</style></head><body>"

public cmd_Records(id)
{
	new motd[1800], len, txt[24], name[96];
	len = formatex(motd, charsmax(motd), "%s<h3>Księga rekordów DD2</h3><table><tr><th>Rekord</th><th>Wynik</th><th>Gracz</th><th>Data</th></tr>", MOTD_STYLE);
	for (new r = 0; r < RECORDS; r++)
	{
		if (g_RecSet[r])
		{
			format_rec(r, g_RecValue[r], txt, charsmax(txt));
			copy(name, charsmax(name), g_RecName2[r]);
			html_escape(name, charsmax(name));
			len += formatex(motd[len], charsmax(motd) - len, "<tr><td>%s</td><td><b>%s</b></td><td>%s</td><td>%s</td></tr>", g_RecName[r], txt, name, g_RecDate[r]);
		}
		else
			len += formatex(motd[len], charsmax(motd) - len, "<tr><td>%s</td><td>-</td><td>wolne miejsce</td><td></td></tr>", g_RecName[r]);
	}
	len += formatex(motd[len], charsmax(motd) - len, "</table><p>Rekordy liczą się od %d graczy na serwerze.</p></body></html>", get_pcvar_num(cvMinPlayers));
	show_motd(id, motd, "Rekordy KlasykCS.pl");
	return PLUGIN_HANDLED;
}

public cmd_Zones(id)
{
	check_week();

	new motd[1800], len, name[96], minKills = get_pcvar_num(cvTitleMin);
	len = formatex(motd, charsmax(motd), "%s<h3>Władcy stref DD2 (ten tydzień)</h3><table><tr><th>Tytuł</th><th>Strefa</th><th>Gracz</th><th>Fragi</th><th>Ty</th></tr>", MOTD_STYLE);
	for (new z = 0; z < ZONES; z++)
	{
		new cnt = 0;
		if (g_LeadCount[z] >= minKills)
		{
			copy(name, charsmax(name), g_LeadName[z]);
			cnt = g_LeadCount[z];
		}
		else if (g_PrevCount[z] >= minKills)
		{
			formatex(name, charsmax(name), "%s (z zeszłego tyg.)", g_PrevName[z]);
			cnt = g_PrevCount[z];
		}
		else
			copy(name, charsmax(name), "wolny tytuł");

		html_escape(name, charsmax(name));
		len += formatex(motd[len], charsmax(motd) - len, "<tr><td><b>%s</b></td><td>%s</td><td>%s</td><td>%d</td><td class=m>%d</td></tr>",
			g_ZoneTitle[z], g_ZoneName[z], name, cnt, g_Loaded[id] ? g_WeekKills[id][z] : 0);
	}
	len += formatex(motd[len], charsmax(motd) - len, "</table><p>Liczy się strefa, w której stoisz, gdy zabijasz. Tytuł od %d fragów, nowy tydzień od poniedziałku.</p></body></html>", minKills);
	show_motd(id, motd, "Władcy stref DD2");
	return PLUGIN_HANDLED;
}

public cmd_MyZone(id)
{
	new z = get_zone(id);
	if (!g_IsDust2)
		client_print_color(id, print_team_default, "%s Strefy działają tylko na DD2.", TAG);
	else if (z < 0)
		client_print_color(id, print_team_default, "%s Stoisz poza strefami.", TAG);
	else
		client_print_color(id, print_team_default, "%s Jesteś w strefie ^4%s^1. Twoje fragi tu w tym tygodniu: ^4%d^1.", TAG, g_ZoneName[z], g_Loaded[id] ? g_WeekKills[id][z] : 0);
	return PLUGIN_HANDLED;
}

public cmd_Pos(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1) || !id) return PLUGIN_HANDLED;

	new Float:o[3];
	pev(id, pev_origin, o);
	new z = zone_at(o);
	console_print(id, "[KlasykCS] Pozycja: %.0f %.0f %.0f | strefa: %s", o[0], o[1], o[2], z >= 0 ? g_ZoneName[z] : "brak");
	return PLUGIN_HANDLED;
}

public cmd_RecReset(id, level, cid)
{
	if (!cmd_access(id, level, cid, 2)) return PLUGIN_HANDLED;

	new arg[8], vkey[8];
	read_argv(1, arg, charsmax(arg));

	if (equali(arg, "all"))
	{
		for (new r = 0; r < RECORDS; r++)
		{
			formatex(vkey, charsmax(vkey), "R%d", r);
			nvault_remove(g_VaultR, vkey);
			g_RecSet[r] = false;
			g_RecLive[r] = 0;
		}
		console_print(id, "[KlasykCS] Skasowano wszystkie rekordy.");
		return PLUGIN_HANDLED;
	}

	new r = str_to_num(arg) - 1;
	if (r < 0 || r >= RECORDS)
	{
		for (new i = 0; i < RECORDS; i++) console_print(id, "%d - %s", i + 1, g_RecName[i]);
		return PLUGIN_HANDLED;
	}

	formatex(vkey, charsmax(vkey), "R%d", r);
	nvault_remove(g_VaultR, vkey);
	g_RecSet[r] = false;
	g_RecLive[r] = 0;
	console_print(id, "[KlasykCS] Skasowano rekord: %s", g_RecName[r]);
	return PLUGIN_HANDLED;
}
