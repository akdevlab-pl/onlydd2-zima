/*
 * KlasykCS.pl - Ekipy
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * Gracze zakladaja ekipe z tagiem i walcza o strefy DD2 oraz tabele tygodnia.
 * Liczy sie to samo co u wladcow stref: frag w strefie, w ktorej stoi zabojca
 * (dane daje klasykcs_dd2, forward klasyk_zone_kill). Strefe trzyma ekipa
 * z najwieksza liczba fragow w tym tygodniu. Tabela: najpierw liczba stref,
 * potem suma fragow. Tydzien: pon 00:00 - nd 24:00, jak w klasykcs_dd2.
 *
 * Wynik ekipy to suma fragow jej obecnych czlonkow. Kto odchodzi, zabiera swoje
 * fragi, a w nowej ekipie zaczyna od zera, wiec rotowanie skladem nic nie daje.
 * Fragi na czlonkach wlasnej ekipy i na botach sie nie licza.
 *
 * Komendy: /ekipa (menu), /ekipa nowa TAG Nazwa, /ekipy (tabela), /ekipy strefy
 * Admin (ADMIN_BAN): amx_ekipy, amx_ekipa_usun <TAG>
 *
 * Wymaga: AMX Mod X 1.10, modul nvault, klasykcs_dd2 1.3+
 */

#include <amxmodx>
#include <amxmisc>
#include <nvault>

#define PLUGIN  "KlasykCS Ekipy"
#define VERSION "1.1"
#define AUTHOR  "AK-DeVLab"

#define TAG "^4[KlasykCS]^1"

#define ZONES        8          // tyle samo co w klasykcs_dd2
#define MAX_TEAMS    64
#define MAX_MEMBERS  8          // gorna granica dla klasyk_ekipy_sklad
#define MIN_MEMBERS  2          // od tylu osob ekipa jest w tabeli i trzyma strefy

#define TAG_MIN      2
#define TAG_MAX      5
#define NAME_MIN     3
#define NAME_MAX     20

#define DAYS_IDLE    30         // po tylu dniach bez gracza ekipa znika
#define DAYS_SOLO    7          // to samo dla ekipy jednoosobowej

#define INVITE_TIME  300.0
#define TASK_WELCOME 5200

native klasyk_get_zone_name(zone, output[], len);

new const g_Reserved[][] = { "ADMIN", "ADMINI", "VIP", "HA", "CT", "TT", "BOT", "SPEC", "HLTV", "MOD", "OWNER" };

/* ---------------- Ekipy ---------------- */

new g_Uid[MAX_TEAMS];                       // 0 = wolne miejsce
new g_Tag[MAX_TEAMS][TAG_MAX + 1], g_Name[MAX_TEAMS][32];
new g_Last[MAX_TEAMS], g_Wins[MAX_TEAMS];
new g_Count[MAX_TEAMS];
// czlonek 0 jest liderem
new g_MemKey[MAX_TEAMS][MAX_MEMBERS][64], g_MemName[MAX_TEAMS][MAX_MEMBERS][32];
new g_MemKills[MAX_TEAMS][MAX_MEMBERS][ZONES];
new g_NextUid = 1;

new g_Hold[ZONES] = { -1, ... };            // ekipa trzymajaca strefe
new g_Said[ZONES];                          // uid ekipy z ostatniego ogloszenia
new g_Week;

new g_ChampWeek, g_ChampTag[TAG_MAX + 1], g_ChampName[32], g_ChampZones, g_ChampKills;

/* ---------------- Gracze ---------------- */

new g_Key[33][64];
new g_Slot[33], g_Mem[33];                  // -1 = bez ekipy
new g_NewTag[33][TAG_MAX + 1];
new g_InvUid[33], Float:g_InvUntil[33], Float:g_InvBlock[33];
new Float:g_CreateBlock[33];

new g_Vault = INVALID_HANDLE, bool:g_Dirty;
new g_MaxPlayers, g_RoundNum;
new cvOn, cvMax, cvMinKills, cvAdRounds;

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvOn       = register_cvar("klasyk_ekipy", "1");
	cvMax      = register_cvar("klasyk_ekipy_sklad", "5");
	cvMinKills = register_cvar("klasyk_ekipy_strefa_min", "5");
	cvAdRounds = register_cvar("klasyk_ekipy_ogloszenie", "8");

	register_clcmd("say", "cmd_Say");
	register_clcmd("say_team", "cmd_Say");
	register_clcmd("ekipa_tag", "cmd_TypeTag");
	register_clcmd("ekipa_nazwa", "cmd_TypeName");

	register_concmd("amx_ekipy", "cmd_AdminList", ADMIN_BAN, "- lista ekip");
	register_concmd("amx_ekipa_usun", "cmd_AdminRemove", ADMIN_BAN, "<TAG> - usuwa ekipę");

	register_logevent("ev_RoundStart", 2, "1=Round_Start");

	g_MaxPlayers = get_maxplayers();
	for (new id = 0; id < sizeof g_Slot; id++) g_Slot[id] = -1;
}

public plugin_cfg()
{
	g_Vault = nvault_open("klasykcs_ekipy");
	if (g_Vault == INVALID_HANDLE)
		set_fail_state("Nie mozna otworzyc nvault klasykcs_ekipy");

	if (!LibraryExists("klasykcs_dd2", LibType_Library))
		log_amx("[Ekipy] Brak klasykcs_dd2, fragi w strefach nie beda liczone.");

	load_all();
	check_week();
	prune_teams();
	refresh_holders();
	for (new z = 0; z < ZONES; z++) g_Said[z] = holder_uid(z);
	flush_vault();
}

public plugin_end()
{
	if (g_Vault == INVALID_HANDLE) return;
	nvault_close(g_Vault);
}

public plugin_natives()
{
	register_library("klasykcs_ekipy");
	register_native("klasyk_get_crew_tag", "native_get_crew_tag");
	set_native_filter("native_filter");
}

public native_filter(const name[], index, trap)
{
	if (!trap && equal(name, "klasyk_get_zone_name")) return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

// klasyk_get_crew_tag(id, output[], len) - zwraca 1, gdy gracz jest w ekipie
public native_get_crew_tag(plugin, params)
{
	new id = get_param(1);
	if (id < 1 || id > 32 || g_Slot[id] < 0 || !get_pcvar_num(cvOn)) return 0;
	set_string(2, g_Tag[g_Slot[id]], get_param(3));
	return 1;
}

/* ---------------- Zapis ---------------- */

vault_set(const vkey[], const data[])
{
	nvault_set(g_Vault, vkey, data);
	g_Dirty = true;
}

vault_remove(const vkey[])
{
	nvault_remove(g_Vault, vkey);
	g_Dirty = true;
}

// nVault zapisuje plik dopiero przy zamknieciu, a restart z panelu nie wywoluje
// plugin_end. Bez tego po restarcie znikalyby ekipy zalozone na biezacej mapie.
flush_vault()
{
	if (!g_Dirty) return;
	nvault_close(g_Vault);
	g_Vault = nvault_open("klasykcs_ekipy");
	if (g_Vault == INVALID_HANDLE)
		set_fail_state("Nie mozna otworzyc nvault klasykcs_ekipy");
	g_Dirty = false;
}

save_team(s)
{
	new vkey[16], data[128];
	formatex(vkey, charsmax(vkey), "T%d", s);
	formatex(data, charsmax(data), "%d ^"%s^" ^"%s^" %d %d", g_Uid[s], g_Tag[s], g_Name[s], g_Last[s], g_Wins[s]);
	vault_set(vkey, data);
}

save_member(s, m)
{
	new vkey[16], data[224], len;
	formatex(vkey, charsmax(vkey), "M%d:%d", s, m);
	len = formatex(data, charsmax(data), "^"%s^" ^"%s^" %d", g_MemKey[s][m], g_MemName[s][m], g_Week);
	for (new z = 0; z < ZONES; z++)
		len += formatex(data[len], charsmax(data) - len, " %d", g_MemKills[s][m][z]);
	vault_set(vkey, data);
}

forget_member(s, m)
{
	new vkey[16];
	formatex(vkey, charsmax(vkey), "M%d:%d", s, m);
	vault_remove(vkey);
}

save_number(const vkey[], value)
{
	new data[16];
	num_to_str(value, data, charsmax(data));
	vault_set(vkey, data);
}

save_holders()
{
	new data[128], len;
	for (new z = 0; z < ZONES; z++)
		len += formatex(data[len], charsmax(data) - len, "%d ", holder_uid(z));
	vault_set("HOLD", data);
}

load_all()
{
	new vkey[16], data[256], ts, num[16], pos;

	g_Week = nvault_get(g_Vault, "WEEK");
	g_NextUid = max(1, nvault_get(g_Vault, "UID"));

	for (new s = 0; s < MAX_TEAMS; s++)
	{
		formatex(vkey, charsmax(vkey), "T%d", s);
		if (!nvault_lookup(g_Vault, vkey, data, charsmax(data), ts)) continue;

		new last[16], wins[16];
		parse(data, num, charsmax(num), g_Tag[s], charsmax(g_Tag[]), g_Name[s], charsmax(g_Name[]), last, charsmax(last), wins, charsmax(wins));
		g_Uid[s] = str_to_num(num);
		g_Last[s] = str_to_num(last);
		g_Wins[s] = str_to_num(wins);

		for (new m = 0; m < MAX_MEMBERS; m++)
		{
			formatex(vkey, charsmax(vkey), "M%d:%d", s, m);
			if (!nvault_lookup(g_Vault, vkey, data, charsmax(data), ts)) break;

			pos = argparse(data, 0, g_MemKey[s][m], charsmax(g_MemKey[][]));
			pos = argparse(data, pos, g_MemName[s][m], charsmax(g_MemName[][]));
			pos = argparse(data, pos, num, charsmax(num));
			new bool:current = (str_to_num(num) == g_Week);
			for (new z = 0; z < ZONES; z++)
			{
				pos = argparse(data, pos, num, charsmax(num));
				g_MemKills[s][m][z] = current ? str_to_num(num) : 0;
			}
			g_Count[s]++;
		}

		if (!g_Uid[s] || !g_Count[s]) remove_team(s);
	}

	if (nvault_lookup(g_Vault, "HOLD", data, charsmax(data), ts))
	{
		pos = 0;
		for (new z = 0; z < ZONES; z++)
		{
			pos = argparse(data, pos, num, charsmax(num));
			g_Hold[z] = find_uid(str_to_num(num));
		}
	}
	refresh_holders();

	if (nvault_lookup(g_Vault, "CHAMP", data, charsmax(data), ts))
	{
		new zones[8], kills[16];
		parse(data, num, charsmax(num), g_ChampTag, charsmax(g_ChampTag), g_ChampName, charsmax(g_ChampName), zones, charsmax(zones), kills, charsmax(kills));
		g_ChampWeek = str_to_num(num);
		g_ChampZones = str_to_num(zones);
		g_ChampKills = str_to_num(kills);
	}
}

prune_teams()
{
	new now = get_systime();
	for (new s = 0; s < MAX_TEAMS; s++)
	{
		if (!g_Uid[s]) continue;
		new days = (g_Count[s] < MIN_MEMBERS) ? DAYS_SOLO : DAYS_IDLE;
		if (now - g_Last[s] > days * 86400)
		{
			log_amx("[Ekipy] [%s] %s usunieta, nikt nie gral od %d dni", g_Tag[s], g_Name[s], days);
			remove_team(s);
		}
	}
}

/* ---------------- Tydzien ---------------- */

// ten sam wzor co w klasykcs_dd2: tydzien od poniedzialku 00:00 (CET)
current_week()
{
	return (get_systime() + 3600 - 345600) / 604800;
}

check_week()
{
	new w = current_week();
	if (w == g_Week) return;

	// mistrz tygodnia, ktory wlasnie sie skonczyl
	new order[MAX_TEAMS], bool:champ = false;
	if (g_Week && rank_teams(order))
	{
		new s = order[0];
		champ = true;
		g_ChampWeek = g_Week;
		copy(g_ChampTag, charsmax(g_ChampTag), g_Tag[s]);
		copy(g_ChampName, charsmax(g_ChampName), g_Name[s]);
		g_ChampZones = zones_held(s);
		g_ChampKills = team_total(s);

		new data[128];
		formatex(data, charsmax(data), "%d ^"%s^" ^"%s^" %d %d", g_ChampWeek, g_ChampTag, g_ChampName, g_ChampZones, g_ChampKills);
		vault_set("CHAMP", data);
		g_Wins[s]++;
		save_team(s);
	}

	g_Week = w;
	save_number("WEEK", g_Week);
	for (new s = 0; s < MAX_TEAMS; s++)
		for (new m = 0; m < g_Count[s]; m++)
			arrayset(g_MemKills[s][m], 0, ZONES);

	arrayset(g_Hold, -1, ZONES);
	arrayset(g_Said, 0, ZONES);
	save_holders();

	if (champ)
		client_print_color(0, print_team_default, "%s Mistrz tygodnia: ^4[%s] %s^1! Strefy są znowu wolne. ^4/ekipy", TAG, g_ChampTag, g_ChampName);
}

/* ---------------- Liczenie ---------------- */

find_uid(uid)
{
	if (uid > 0)
		for (new s = 0; s < MAX_TEAMS; s++)
			if (g_Uid[s] == uid) return s;
	return -1;
}

find_tag(const tag[])
{
	for (new s = 0; s < MAX_TEAMS; s++)
		if (g_Uid[s] && equali(g_Tag[s], tag)) return s;
	return -1;
}

holder_uid(z) return g_Hold[z] < 0 ? 0 : g_Uid[g_Hold[z]];

bool:eligible(s) return g_Uid[s] && g_Count[s] >= MIN_MEMBERS;

team_zone(s, z)
{
	new n = 0;
	for (new m = 0; m < g_Count[s]; m++) n += g_MemKills[s][m][z];
	return n;
}

member_total(s, m)
{
	new n = 0;
	for (new z = 0; z < ZONES; z++) n += g_MemKills[s][m][z];
	return n;
}

team_total(s)
{
	new n = 0;
	for (new m = 0; m < g_Count[s]; m++) n += member_total(s, m);
	return n;
}

zones_held(s)
{
	new n = 0;
	for (new z = 0; z < ZONES; z++) if (g_Hold[z] == s) n++;
	return n;
}

// przy remisie strefa zostaje u ekipy, ktora ma ja teraz
refresh_holders()
{
	new minKills = max(1, get_pcvar_num(cvMinKills)), bool:changed = false;
	for (new z = 0; z < ZONES; z++)
	{
		new cur = g_Hold[z], best = minKills - 1;
		if (cur >= 0)
		{
			new n = eligible(cur) ? team_zone(cur, z) : 0;
			if (n >= minKills) best = n;
			else cur = -1;
		}
		for (new s = 0; s < MAX_TEAMS; s++)
		{
			if (!eligible(s)) continue;
			new n = team_zone(s, z);
			if (n > best)
			{
				best = n;
				cur = s;
			}
		}
		if (cur != g_Hold[z])
		{
			g_Hold[z] = cur;
			changed = true;
		}
	}
	if (changed) save_holders();
}

// kolejnosc w tabeli, zwraca liczbe ekip z co najmniej jednym fragiem
rank_teams(order[MAX_TEAMS])
{
	new n = 0, score[MAX_TEAMS];
	for (new s = 0; s < MAX_TEAMS; s++)
	{
		if (!eligible(s)) continue;
		new total = team_total(s);
		if (!total) continue;

		new value = zones_held(s) * 1000000 + total, pos = n;
		while (pos > 0 && (score[pos - 1] < value || (score[pos - 1] == value && g_Uid[order[pos - 1]] > g_Uid[s])))
		{
			score[pos] = score[pos - 1];
			order[pos] = order[pos - 1];
			pos--;
		}
		score[pos] = value;
		order[pos] = s;
		n++;
	}
	return n;
}

team_place(s)
{
	new order[MAX_TEAMS], n = rank_teams(order);
	for (new i = 0; i < n; i++) if (order[i] == s) return i + 1;
	return 0;
}

// forward z klasykcs_dd2: frag w strefie, juz po sprawdzeniu minimum graczy
public klasyk_zone_kill(killer, victim, zone)
{
	if (!get_pcvar_num(cvOn) || zone < 0 || zone >= ZONES) return;

	check_week();
	new s = g_Slot[killer];
	if (s < 0 || g_Slot[victim] == s || is_user_bot(victim)) return;

	g_MemKills[s][g_Mem[killer]][zone]++;
	save_member(s, g_Mem[killer]);
	refresh_holders();
}

/* ---------------- Sklad ---------------- */

max_members() return clamp(get_pcvar_num(cvMax), MIN_MEMBERS, MAX_MEMBERS);

link_player(id)
{
	g_Slot[id] = g_Mem[id] = -1;
	if (!g_Key[id][0]) return;

	for (new s = 0; s < MAX_TEAMS; s++)
		for (new m = 0; m < g_Count[s]; m++)
			if (equal(g_MemKey[s][m], g_Key[id]))
			{
				g_Slot[id] = s;
				g_Mem[id] = m;
				return;
			}
}

link_all()
{
	for (new id = 1; id <= g_MaxPlayers; id++) link_player(id);
}

add_member(s, id)
{
	new m = g_Count[s]++;
	copy(g_MemKey[s][m], charsmax(g_MemKey[][]), g_Key[id]);
	player_name(id, g_MemName[s][m], charsmax(g_MemName[][]));
	arrayset(g_MemKills[s][m], 0, ZONES);
	save_member(s, m);
	g_InvUid[id] = 0;
	link_player(id);
	flush_vault();
}

remove_member(s, m)
{
	if (g_Count[s] <= 1)
	{
		remove_team(s);
	}
	else
	{
		for (new i = m; i < g_Count[s] - 1; i++)
		{
			copy_member(s, i, i + 1);
			save_member(s, i);
		}
		g_Count[s]--;
		forget_member(s, g_Count[s]);
	}
	link_all();
	refresh_holders();
	flush_vault();
}

copy_member(s, to, from)
{
	copy(g_MemKey[s][to], charsmax(g_MemKey[][]), g_MemKey[s][from]);
	copy(g_MemName[s][to], charsmax(g_MemName[][]), g_MemName[s][from]);
	for (new z = 0; z < ZONES; z++) g_MemKills[s][to][z] = g_MemKills[s][from][z];
}

remove_team(s)
{
	new vkey[16];
	formatex(vkey, charsmax(vkey), "T%d", s);
	vault_remove(vkey);
	for (new m = 0; m < MAX_MEMBERS; m++) forget_member(s, m);

	for (new z = 0; z < ZONES; z++) if (g_Hold[z] == s) g_Hold[z] = -1;
	g_Uid[s] = g_Count[s] = g_Wins[s] = g_Last[s] = 0;
	g_Tag[s][0] = g_Name[s][0] = 0;
	link_all();
	refresh_holders();
	save_holders();
}

tell_team(s, const text[])
{
	for (new i = 1; i <= g_MaxPlayers; i++)
		if (is_user_connected(i) && g_Slot[i] == s)
			client_print_color(i, print_team_default, "%s %s", TAG, text);
}

/* ---------------- Wejscie i wyjscie ---------------- */

public client_authorized(id)
{
	reset_player(id);
	if (is_user_bot(id) || is_user_hltv(id)) return;

	build_key(id);
	link_player(id);
}

public client_putinserver(id)
{
	if (g_Slot[id] < 0) return;

	new s = g_Slot[id];
	g_Last[s] = get_systime();
	save_team(s);
	player_name(id, g_MemName[s][g_Mem[id]], charsmax(g_MemName[][]));
	save_member(s, g_Mem[id]);
	set_task(14.0, "task_Welcome", TASK_WELCOME + id);
}

public client_disconnected(id)
{
	remove_task(TASK_WELCOME + id);
	reset_player(id);
}

// gracze bez SteamID sa zapisywani po nicku, wiec nowy nick to inny gracz
public client_infochanged(id)
{
	if (!is_user_connected(id) || g_Key[id][0] != '#') return;

	new newName[32], oldName[32];
	get_user_info(id, "name", newName, charsmax(newName));
	get_user_name(id, oldName, charsmax(oldName));
	if (equal(newName, oldName)) return;

	formatex(g_Key[id], charsmax(g_Key[]), "#%s", newName);
	g_InvUid[id] = 0;
	link_player(id);
}

reset_player(id)
{
	g_Key[id][0] = g_NewTag[id][0] = 0;
	g_Slot[id] = g_Mem[id] = -1;
	g_InvUid[id] = 0;
	g_InvUntil[id] = g_InvBlock[id] = g_CreateBlock[id] = 0.0;
}

// taki sam klucz gracza jak w klasykcs_rangi i klasykcs_dd2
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

player_name(id, out[], len)
{
	get_user_name(id, out, len);
	replace_all(out, len, "^"", "'");
}

public task_Welcome(taskid)
{
	new id = taskid - TASK_WELCOME, s = g_Slot[id];
	if (!is_user_connected(id) || s < 0 || !get_pcvar_num(cvOn)) return;

	check_week();
	new place = team_place(s);
	if (place)
		client_print_color(id, print_team_default, "%s Twoja ekipa ^4[%s] %s^1 jest na ^4%d. miejscu^1. Strefy: ^4%d^1. ^4/ekipy", TAG, g_Tag[s], g_Name[s], place, zones_held(s));
	else if (g_Count[s] < MIN_MEMBERS)
		client_print_color(id, print_team_default, "%s Ekipa ^4[%s]^1 wejdzie do tabeli, gdy będą w niej %d osoby. Zaproś kogoś: ^4/ekipa", TAG, g_Tag[s], MIN_MEMBERS);
	else
		client_print_color(id, print_team_default, "%s Ekipa ^4[%s] %s^1 nie ma jeszcze fragów w tym tygodniu. ^4/ekipy", TAG, g_Tag[s], g_Name[s]);
}

/* ---------------- Runda ---------------- */

public ev_RoundStart()
{
	flush_vault();
	if (!get_pcvar_num(cvOn)) return;
	check_week();
	g_RoundNum++;

	// zmiany stref zbieramy i podajemy raz, na poczatku rundy
	new said = 0;
	for (new z = 0; z < ZONES && said < 3; z++)
	{
		new uid = holder_uid(z);
		if (uid == g_Said[z]) continue;

		new old = find_uid(g_Said[z]);
		g_Said[z] = uid;
		if (!uid) continue;

		new s = g_Hold[z], zone[32], n = team_zone(s, z);
		zone_name(z, zone, charsmax(zone));
		if (old >= 0)
			client_print_color(0, print_team_default, "%s Ekipa ^4[%s] %s^1 przejmuje strefę ^4%s^1 (%d %s) od ^4[%s]^1.", TAG, g_Tag[s], g_Name[s], zone, n, frag_word(n), g_Tag[old]);
		else
			client_print_color(0, print_team_default, "%s Ekipa ^4[%s] %s^1 zajmuje strefę ^4%s^1 (%d %s).", TAG, g_Tag[s], g_Name[s], zone, n, frag_word(n));
		said++;
	}

	new every = get_pcvar_num(cvAdRounds);
	if (!said && every > 0 && g_RoundNum % every == 0) show_ad();
}

show_ad()
{
	new order[MAX_TEAMS], n = rank_teams(order);
	if (n && random(2))
	{
		new s = order[0];
		client_print_color(0, print_team_default, "%s W tabeli ekip prowadzi ^4[%s] %s^1. Strefy: ^4%d^1. Pokonacie ich? ^4/ekipy", TAG, g_Tag[s], g_Name[s], zones_held(s));
	}
	else
		client_print_color(0, print_team_default, "%s Grasz ze znajomymi? Załóżcie ekipę z tagiem i walczcie o strefy DD2: ^4/ekipa", TAG);
}

/* ---------------- Czat i wpisywanie nazwy ---------------- */

public cmd_Say(id)
{
	new text[128], cmd[16], rest[112];
	read_args(text, charsmax(text));
	remove_quotes(text);
	trim(text);
	if (text[0] != '/') return PLUGIN_CONTINUE;

	argbreak(text, cmd, charsmax(cmd), rest, charsmax(rest));
	trim(rest);

	if (!equali(cmd, "/ekipa") && !equali(cmd, "/ekipy")) return PLUGIN_CONTINUE;
	if (!get_pcvar_num(cvOn))
	{
		client_print_color(id, print_team_default, "%s Ekipy są teraz wyłączone.", TAG);
		return PLUGIN_HANDLED;
	}

	check_week();
	if (equali(cmd, "/ekipy"))
	{
		if (equali(rest, "strefy")) show_zones(id);
		else show_table(id);
		return PLUGIN_HANDLED;
	}

	new sub[16], args[112], tag[32], name[112];
	argbreak(rest, sub, charsmax(sub), args, charsmax(args));
	if (equali(sub, "nowa"))
	{
		argbreak(args, tag, charsmax(tag), name, charsmax(name));
		trim(name);
		remove_quotes(name);
		if (can_create(id) && check_tag(id, tag) && check_name(id, name))
			create_team(id, tag, name);
	}
	else
		show_menu_main(id);
	return PLUGIN_HANDLED;
}

public cmd_TypeTag(id)
{
	new tag[32];
	read_args(tag, charsmax(tag));
	remove_quotes(tag);
	trim(tag);
	if (!can_create(id) || !check_tag(id, tag)) return PLUGIN_HANDLED;

	copy(g_NewTag[id], charsmax(g_NewTag[]), tag);
	client_print_color(id, print_team_default, "%s Tag ^4[%s]^1 jest wolny. Teraz wpisz nazwę ekipy i naciśnij ENTER.", TAG, tag);
	client_cmd(id, "messagemode ekipa_nazwa");
	return PLUGIN_HANDLED;
}

public cmd_TypeName(id)
{
	new name[64], tag[32];
	read_args(name, charsmax(name));
	remove_quotes(name);
	trim(name);
	if (!g_NewTag[id][0] || !can_create(id)) return PLUGIN_HANDLED;

	// tag mogl zostac zajety w miedzyczasie
	copy(tag, charsmax(tag), g_NewTag[id]);
	if (check_tag(id, tag) && check_name(id, name))
		create_team(id, tag, name);
	return PLUGIN_HANDLED;
}

bool:can_create(id)
{
	if (!is_user_connected(id) || !get_pcvar_num(cvOn)) return false;
	if (!g_Key[id][0])
	{
		client_print_color(id, print_team_default, "%s Twoje konto jeszcze się wczytuje, spróbuj za chwilę.", TAG);
		return false;
	}
	if (g_Slot[id] >= 0)
	{
		client_print_color(id, print_team_default, "%s Jesteś już w ekipie ^4[%s]^1.", TAG, g_Tag[g_Slot[id]]);
		return false;
	}
	if (g_CreateBlock[id] > get_gametime())
	{
		client_print_color(id, print_team_default, "%s Nową ekipę założysz za %d s.", TAG, floatround(g_CreateBlock[id] - get_gametime(), floatround_ceil));
		return false;
	}
	return true;
}

// sprawdza i zamienia tag na wielkie litery
bool:check_tag(id, tag[])
{
	new n = strlen(tag), bool:ok = (n >= TAG_MIN && n <= TAG_MAX);
	strtoupper(tag);
	for (new i = 0; ok && i < n; i++)
		ok = (tag[i] >= 'A' && tag[i] <= 'Z') || (tag[i] >= '0' && tag[i] <= '9');
	if (!ok)
	{
		client_print_color(id, print_team_default, "%s Tag ma mieć od %d do %d znaków, tylko litery A-Z i cyfry, np. ^4DD2^1.", TAG, TAG_MIN, TAG_MAX);
		return false;
	}
	for (new i = 0; i < sizeof g_Reserved; i++)
		if (equal(tag, g_Reserved[i]))
		{
			client_print_color(id, print_team_default, "%s Tag ^4[%s]^1 jest zarezerwowany, wybierz inny.", TAG, tag);
			return false;
		}
	if (find_tag(tag) >= 0)
	{
		client_print_color(id, print_team_default, "%s Tag ^4[%s]^1 jest już zajęty.", TAG, tag);
		return false;
	}
	return true;
}

bool:check_name(id, name[])
{
	new letters = 0;
	for (new i = 0; name[i]; i++)
	{
		new c = name[i] & 0xFF;
		// znaki sterujace, cudzyslow i znaki, ktore psuja menu albo okno HTML
		if (c < 32 || c == '"' || c == '\' || c == '<' || c == '>' || c == '&' || c == '%' || c == '#') name[i] = ' ';
		if ((c & 0xC0) != 0x80) letters++;
	}
	trim(name);
	if (letters < NAME_MIN || letters > NAME_MAX || strlen(name) < NAME_MIN || strlen(name) > charsmax(g_Name[]))
	{
		client_print_color(id, print_team_default, "%s Nazwa ekipy ma mieć od %d do %d znaków.", TAG, NAME_MIN, NAME_MAX);
		return false;
	}
	for (new s = 0; s < MAX_TEAMS; s++)
		if (g_Uid[s] && equali(g_Name[s], name))
		{
			client_print_color(id, print_team_default, "%s Ekipa ^4%s^1 już istnieje.", TAG, name);
			return false;
		}
	return true;
}

create_team(id, const tag[], const name[])
{
	new s = 0;
	while (s < MAX_TEAMS && g_Uid[s]) s++;
	if (s == MAX_TEAMS)
	{
		client_print_color(id, print_team_default, "%s Jest już %d ekip i nie ma miejsca na nową.", TAG, MAX_TEAMS);
		return;
	}

	g_Uid[s] = g_NextUid++;
	save_number("UID", g_NextUid);
	copy(g_Tag[s], charsmax(g_Tag[]), tag);
	copy(g_Name[s], charsmax(g_Name[]), name);
	g_Last[s] = get_systime();
	g_Wins[s] = g_Count[s] = 0;
	save_team(s);
	add_member(s, id);

	g_NewTag[id][0] = 0;
	g_CreateBlock[id] = get_gametime() + 120.0;

	new nick[32];
	get_user_name(id, nick, charsmax(nick));
	log_amx("[Ekipy] %s <%s> zaklada [%s] %s", nick, g_Key[id], tag, name);
	client_print_color(0, id, "%s ^3%s^1 zakłada ekipę ^4[%s] %s^1!", TAG, nick, tag, name);
	client_print_color(id, print_team_default, "%s Zaproś znajomych: ^4/ekipa^1. Ekipa liczy się w tabeli od %d osób.", TAG, MIN_MEMBERS);
}

/* ---------------- Menu ---------------- */

enum { A_NEW = 1, A_INVITE_OK, A_INVITE_NO, A_SQUAD, A_INVITE, A_KICK, A_LEAD, A_LEAVE, A_REMOVE, A_TABLE, A_ZONES, A_RULES };

add_action(menu, const text[], action)
{
	new info[8];
	num_to_str(action, info, charsmax(info));
	menu_additem(menu, text, info);
}

finish_menu(id, menu)
{
	menu_setprop(menu, MPROP_EXITNAME, "Wyjdź");
	menu_setprop(menu, MPROP_BACKNAME, "Wstecz");
	menu_setprop(menu, MPROP_NEXTNAME, "Dalej");
	menu_display(id, menu);
}

bool:has_invite(id)
{
	return g_InvUid[id] && g_InvUntil[id] > get_gametime() && find_uid(g_InvUid[id]) >= 0;
}

show_menu_main(id)
{
	new title[128], text[96], s = g_Slot[id], menu;
	if (s < 0)
	{
		menu = menu_create("\yEkipy KlasykCS.pl^n\dNie masz jeszcze ekipy", "menu_Main");
		if (has_invite(id))
		{
			formatex(text, charsmax(text), "\yDołącz do [%s] %s", g_Tag[find_uid(g_InvUid[id])], g_Name[find_uid(g_InvUid[id])]);
			add_action(menu, text, A_INVITE_OK);
			add_action(menu, "Odrzuć zaproszenie", A_INVITE_NO);
		}
		add_action(menu, "Załóż ekipę", A_NEW);
	}
	else
	{
		new place = team_place(s);
		if (place) formatex(text, charsmax(text), "Miejsce: %d, strefy: %d", place, zones_held(s));
		else copy(text, charsmax(text), "Poza tabelą");
		formatex(title, charsmax(title), "\y[%s] %s^n\d%s", g_Tag[s], g_Name[s], text);
		menu = menu_create(title, "menu_Main");

		formatex(text, charsmax(text), "Skład \d(%d/%d)", g_Count[s], max(g_Count[s], max_members()));
		add_action(menu, text, A_SQUAD);
		if (g_Mem[id] == 0)
		{
			add_action(menu, "Zaproś gracza", A_INVITE);
			if (g_Count[s] > 1)
			{
				add_action(menu, "Wyrzuć z ekipy", A_KICK);
				add_action(menu, "Oddaj dowodzenie", A_LEAD);
			}
		}
	}
	add_action(menu, "Tabela tygodnia \d(/ekipy)", A_TABLE);
	add_action(menu, "Kto trzyma strefy", A_ZONES);
	add_action(menu, "Zasady", A_RULES);
	if (s >= 0)
	{
		if (g_Count[s] > 1) add_action(menu, "Odejdź z ekipy", A_LEAVE);
		if (g_Mem[id] == 0) add_action(menu, "\rRozwiąż ekipę", A_REMOVE);
	}
	finish_menu(id, menu);
}

menu_choice(menu, item)
{
	new info[8];
	if (item >= 0) menu_item_getinfo(menu, item, _, info, charsmax(info));
	menu_destroy(menu);
	return str_to_num(info);
}

public menu_Main(id, menu, item)
{
	new action = menu_choice(menu, item);
	if (!action || !is_user_connected(id) || !get_pcvar_num(cvOn)) return PLUGIN_HANDLED;

	switch (action)
	{
		case A_NEW:
		{
			if (!can_create(id)) return PLUGIN_HANDLED;
			client_print_color(id, print_team_default, "%s Wpisz tag ekipy (%d-%d liter lub cyfr) i naciśnij ENTER.", TAG, TAG_MIN, TAG_MAX);
			client_cmd(id, "messagemode ekipa_tag");
		}
		case A_INVITE_OK: accept_invite(id);
		case A_INVITE_NO: decline_invite(id);
		case A_SQUAD:     show_squad(id);
		case A_INVITE:    show_menu_invite(id);
		case A_KICK, A_LEAD: show_menu_member(id, action);
		case A_LEAVE, A_REMOVE: show_menu_confirm(id, action);
		case A_TABLE:     show_table(id);
		case A_ZONES:     show_zones(id);
		case A_RULES:     show_rules(id);
	}
	return PLUGIN_HANDLED;
}

/* Zaproszenia */

bool:is_leader(id) return g_Slot[id] >= 0 && g_Mem[id] == 0;

bool:has_room(id, s)
{
	if (g_Count[s] < max_members()) return true;
	client_print_color(id, print_team_default, "%s Ekipa ^4[%s]^1 ma już pełny skład (%d).", TAG, g_Tag[s], max_members());
	return false;
}

show_menu_invite(id)
{
	if (!is_leader(id) || !has_room(id, g_Slot[id])) return;

	new menu = menu_create("\yKogo zaprosić?^n\dGracze bez ekipy", "menu_Invite"), name[32], n = 0;
	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (!is_user_connected(i) || !g_Key[i][0] || g_Slot[i] >= 0) continue;
		get_user_name(i, name, charsmax(name));
		add_action(menu, name, get_user_userid(i));
		n++;
	}
	if (!n)
	{
		menu_destroy(menu);
		client_print_color(id, print_team_default, "%s Nie ma teraz na serwerze graczy bez ekipy.", TAG);
		return;
	}
	finish_menu(id, menu);
}

public menu_Invite(id, menu, item)
{
	new userid = menu_choice(menu, item);
	if (!userid || !is_user_connected(id) || !is_leader(id) || !has_room(id, g_Slot[id])) return PLUGIN_HANDLED;

	new target = find_player("k", userid), s = g_Slot[id], name[32];
	if (!target || !g_Key[target][0] || g_Slot[target] >= 0)
	{
		client_print_color(id, print_team_default, "%s Tego gracza nie można już zaprosić.", TAG);
		return PLUGIN_HANDLED;
	}
	get_user_name(target, name, charsmax(name));
	if (has_invite(target) || g_InvBlock[target] > get_gametime())
	{
		client_print_color(id, target, "%s ^3%s^1 dostał niedawno zaproszenie, spróbuj za kilka minut.", TAG, name);
		return PLUGIN_HANDLED;
	}

	g_InvUid[target] = g_Uid[s];
	g_InvUntil[target] = get_gametime() + INVITE_TIME;
	g_InvBlock[target] = g_InvUntil[target];
	client_print_color(id, target, "%s Zaproszenie do ^3%s^1 wysłane.", TAG, name);

	get_user_name(id, name, charsmax(name));
	client_print_color(target, id, "%s ^3%s^1 zaprasza Cię do ekipy ^4[%s] %s^1. Wpisz ^4/ekipa^1, żeby odpowiedzieć.", TAG, name, g_Tag[s], g_Name[s]);
	// zywemu graczowi menu nie wyskakuje w srodku walki
	new old, keys;
	if (!is_user_alive(target) && !get_user_menu(target, old, keys)) show_menu_main(target);
	return PLUGIN_HANDLED;
}

accept_invite(id)
{
	if (g_Slot[id] >= 0) return;
	if (!has_invite(id))
	{
		client_print_color(id, print_team_default, "%s To zaproszenie jest już nieaktualne.", TAG);
		return;
	}
	new s = find_uid(g_InvUid[id]);
	if (!has_room(id, s)) return;

	add_member(s, id);
	refresh_holders();

	new name[32];
	get_user_name(id, name, charsmax(name));
	log_amx("[Ekipy] %s <%s> dolacza do [%s]", name, g_Key[id], g_Tag[s]);
	client_print_color(0, id, "%s ^3%s^1 dołącza do ekipy ^4[%s] %s^1.", TAG, name, g_Tag[s], g_Name[s]);
}

decline_invite(id)
{
	new s = find_uid(g_InvUid[id]);
	g_InvUid[id] = 0;
	if (s < 0) return;

	new name[32];
	get_user_name(id, name, charsmax(name));
	client_print_color(id, print_team_default, "%s Zaproszenie odrzucone.", TAG);
	for (new i = 1; i <= g_MaxPlayers; i++)
		if (is_user_connected(i) && g_Slot[i] == s && g_Mem[i] == 0)
			client_print_color(i, id, "%s ^3%s^1 odrzuca zaproszenie do ekipy.", TAG, name);
}

/* Wyrzucanie i oddanie dowodzenia: lista bez lidera */

show_menu_member(id, action)
{
	if (!is_leader(id)) return;

	new s = g_Slot[id];
	if (g_Count[s] < 2) return;
	new menu = menu_create(action == A_KICK ? "\yKogo wyrzucić?^n\dJego fragi znikną z wyniku ekipy" : "\yKto ma dowodzić ekipą?", "menu_Member");
	for (new m = 1; m < g_Count[s]; m++)
	{
		// klucz gracza, bo skladem moze ktos zmienic, zanim lider wybierze
		new info[80];
		formatex(info, charsmax(info), "%c%s", action == A_KICK ? 'k' : 'l', g_MemKey[s][m]);
		menu_additem(menu, g_MemName[s][m], info);
	}
	finish_menu(id, menu);
}

public menu_Member(id, menu, item)
{
	new info[80];
	if (item >= 0) menu_item_getinfo(menu, item, _, info, charsmax(info));
	menu_destroy(menu);
	if (!info[0] || !is_user_connected(id) || !is_leader(id)) return PLUGIN_HANDLED;

	new s = g_Slot[id], m = 1;
	while (m < g_Count[s] && !equal(g_MemKey[s][m], info[1])) m++;
	if (m == g_Count[s]) return PLUGIN_HANDLED;

	new name[32], text[160];
	copy(name, charsmax(name), g_MemName[s][m]);
	if (info[0] == 'k')
	{
		log_amx("[Ekipy] [%s] wyrzuca %s <%s>", g_Tag[s], name, g_MemKey[s][m]);
		formatex(text, charsmax(text), "Lider wyrzuca ^4%s^1 z ekipy ^4[%s]^1.", name, g_Tag[s]);
		tell_team(s, text);
		remove_member(s, m);
	}
	else
	{
		make_leader(s, m);
		formatex(text, charsmax(text), "Nowym liderem ekipy ^4[%s]^1 jest ^4%s^1.", g_Tag[s], name);
		tell_team(s, text);
	}
	return PLUGIN_HANDLED;
}

make_leader(s, m)
{
	new key[64], name[32], kills[ZONES];
	copy(key, charsmax(key), g_MemKey[s][m]);
	copy(name, charsmax(name), g_MemName[s][m]);
	for (new z = 0; z < ZONES; z++) kills[z] = g_MemKills[s][m][z];

	copy_member(s, m, 0);
	copy(g_MemKey[s][0], charsmax(g_MemKey[][]), key);
	copy(g_MemName[s][0], charsmax(g_MemName[][]), name);
	for (new z = 0; z < ZONES; z++) g_MemKills[s][0][z] = kills[z];
	save_member(s, 0);
	save_member(s, m);
	link_all();
}

/* Odejscie i rozwiazanie */

show_menu_confirm(id, action)
{
	new s = g_Slot[id];
	if (s < 0) return;

	new title[160];
	if (action == A_LEAVE)
		formatex(title, charsmax(title), "\yOdejść z ekipy [%s]?^n\dTwoje fragi z tego tygodnia znikną z jej wyniku", g_Tag[s]);
	else
		formatex(title, charsmax(title), "\yRozwiązać ekipę [%s]?^n\dTego nie da się cofnąć", g_Tag[s]);

	new menu = menu_create(title, "menu_Confirm");
	add_action(menu, "Nie", 0);
	add_action(menu, action == A_LEAVE ? "Tak, odchodzę" : "\rTak, rozwiąż", action);
	finish_menu(id, menu);
}

public menu_Confirm(id, menu, item)
{
	new action = menu_choice(menu, item), s = g_Slot[id];
	if (!action || !is_user_connected(id) || s < 0) return PLUGIN_HANDLED;

	new name[32], text[160];
	get_user_name(id, name, charsmax(name));
	if (action == A_LEAVE)
	{
		log_amx("[Ekipy] %s <%s> odchodzi z [%s]", name, g_Key[id], g_Tag[s]);
		if (g_Mem[id] == 0 && g_Count[s] > 1)
			formatex(text, charsmax(text), "^4%s^1 odchodzi z ekipy ^4[%s]^1. Nowy lider: ^4%s^1.", name, g_Tag[s], g_MemName[s][1]);
		else
			formatex(text, charsmax(text), "^4%s^1 odchodzi z ekipy ^4[%s]^1.", name, g_Tag[s]);
		tell_team(s, text);
		remove_member(s, g_Mem[id]);
	}
	else if (g_Mem[id] == 0)
	{
		log_amx("[Ekipy] %s <%s> rozwiazuje [%s] %s", name, g_Key[id], g_Tag[s], g_Name[s]);
		formatex(text, charsmax(text), "Lider rozwiązał ekipę ^4[%s] %s^1.", g_Tag[s], g_Name[s]);
		tell_team(s, text);
		remove_team(s);
		flush_vault();
	}
	return PLUGIN_HANDLED;
}

/* ---------------- Okna ---------------- */

// klient CS pokazuje najwyzej 1536 bajtow, dlatego tabela konczy sie na 10 ekipach
#define MOTD_LEN   1536
#define MOTD_STYLE "<html><head><meta charset=^"utf-8^"><style>body{background:#14161a;color:#e8dcc0;font:12px Verdana}h3,th{color:#e0b050;text-align:left}td,th{padding:3px 8px}</style></head><body>"

html_escape(str[], len)
{
	replace_all(str, len, "&", "&amp;");
	replace_all(str, len, "<", "&lt;");
	replace_all(str, len, ">", "&gt;");
}

frag_word(n)
{
	new w[8];
	if (n == 1) copy(w, charsmax(w), "frag");
	else if (n % 10 >= 2 && n % 10 <= 4 && (n % 100 < 10 || n % 100 >= 20)) copy(w, charsmax(w), "fragi");
	else copy(w, charsmax(w), "fragów");
	return w;
}

zone_name(z, out[], len)
{
	if (!LibraryExists("klasykcs_dd2", LibType_Library) || !klasyk_get_zone_name(z, out, len))
		formatex(out, len, "Strefa %d", z + 1);
}

show_table(id)
{
	new motd[MOTD_LEN], len, order[MAX_TEAMS], n = rank_teams(order);
	len = formatex(motd, charsmax(motd), "%s<h3>Tabela ekip (ten tydzień)</h3>", MOTD_STYLE);

	if (!n)
		len += formatex(motd[len], charsmax(motd) - len, "<p>Żadna ekipa nie ma jeszcze punktów. Załóż swoją: /ekipa</p>");
	else
	{
		len += formatex(motd[len], charsmax(motd) - len, "<table><tr><th>#<th>Ekipa<th>Strefy<th>Fragi<th>Skład<th>Mistrz</tr>");
		for (new i = 0; i < n && i < 10; i++)
		{
			new s = order[i];
			len += formatex(motd[len], charsmax(motd) - len, "<tr><td>%d<td><b>[%s]</b> %s<td>%d<td>%d<td>%d<td>%dx</tr>",
				i + 1, g_Tag[s], g_Name[s], zones_held(s), team_total(s), g_Count[s], g_Wins[s]);
		}
		len += formatex(motd[len], charsmax(motd) - len, "</table>");
	}

	if (g_Slot[id] >= 0)
	{
		new place = team_place(g_Slot[id]);
		if (place > 10) len += formatex(motd[len], charsmax(motd) - len, "<p>Twoja ekipa: %d. miejsce</p>", place);
	}
	if (g_ChampWeek && g_ChampWeek == g_Week - 1)
		len += formatex(motd[len], charsmax(motd) - len, "<p>Mistrz zeszłego tygodnia: <b>[%s] %s</b></p>", g_ChampTag, g_ChampName);
	formatex(motd[len], charsmax(motd) - len, "</body></html>");
	show_motd(id, motd, "Ekipy KlasykCS.pl");
}

show_zones(id)
{
	new motd[MOTD_LEN], len, zone[32], mine = g_Slot[id];
	len = formatex(motd, charsmax(motd), "%s<h3>Strefy ekip (ten tydzień)</h3><table><tr><th>Strefa<th>Ekipa<th>Fragi%s</tr>", MOTD_STYLE, mine >= 0 ? "<th>Wy" : "");
	for (new z = 0; z < ZONES; z++)
	{
		new s = g_Hold[z];
		zone_name(z, zone, charsmax(zone));
		if (s >= 0)
			len += formatex(motd[len], charsmax(motd) - len, "<tr><td>%s<td><b>[%s]</b> %s<td>%d", zone, g_Tag[s], g_Name[s], team_zone(s, z));
		else
			len += formatex(motd[len], charsmax(motd) - len, "<tr><td>%s<td>wolna<td>-", zone);
		if (mine >= 0) len += formatex(motd[len], charsmax(motd) - len, "<td>%d", team_zone(mine, z));
		len += formatex(motd[len], charsmax(motd) - len, "</tr>");
	}
	formatex(motd[len], charsmax(motd) - len, "</table><p>Strefę zajmuje ekipa z największą liczbą fragów, od %d.</p></body></html>", max(1, get_pcvar_num(cvMinKills)));
	show_motd(id, motd, "Strefy ekip");
}

show_squad(id)
{
	new s = g_Slot[id];
	if (s < 0) return;

	new motd[MOTD_LEN], len, name[96], zone[32];
	len = formatex(motd, charsmax(motd), "%s<h3>[%s] %s</h3><table><tr><th>Gracz<th>Fragi<th>Najlepsza strefa</tr>", MOTD_STYLE, g_Tag[s], g_Name[s]);
	for (new m = 0; m < g_Count[s]; m++)
	{
		new best = 0;
		for (new z = 1; z < ZONES; z++) if (g_MemKills[s][m][z] > g_MemKills[s][m][best]) best = z;
		if (g_MemKills[s][m][best]) zone_name(best, zone, charsmax(zone));
		else copy(zone, charsmax(zone), "-");

		copy(name, charsmax(name), g_MemName[s][m]);
		html_escape(name, charsmax(name));
		len += formatex(motd[len], charsmax(motd) - len, "<tr><td>%s%s<td>%d<td>%s</tr>", name, m ? "" : " (lider)", member_total(s, m), zone);
	}
	formatex(motd[len], charsmax(motd) - len, "</table><p>Mistrz tygodnia: %d x</p></body></html>", g_Wins[s]);
	show_motd(id, motd, "Twoja ekipa");
}

show_rules(id)
{
	new motd[MOTD_LEN], len;
	len = formatex(motd, charsmax(motd), "%s<h3>Ekipy, zasady</h3><ul>", MOTD_STYLE);
	len += formatex(motd[len], charsmax(motd) - len, "<li>Ekipa ma do %d osób. W tabeli jest od %d osób.</li>", max_members(), MIN_MEMBERS);
	len += formatex(motd[len], charsmax(motd) - len, "<li>Każdy frag w strefie DD2 liczy się dla ekipy. Decyduje miejsce, w którym stoisz.</li>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Strefę trzyma ekipa z największą liczbą fragów, od %d.</li>", max(1, get_pcvar_num(cvMinKills)));
	len += formatex(motd[len], charsmax(motd) - len, "<li>W tabeli wygrywa liczba stref, potem fragi.</li>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Nie liczą się fragi na swojej ekipie i na botach.</li>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Kto odchodzi, zabiera swoje fragi.</li>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Nowy tydzień zaczyna się w poniedziałek o północy.</li>");
	formatex(motd[len], charsmax(motd) - len, "<li>Ekipa nie daje żadnej przewagi w grze.</li></ul></body></html>");
	show_motd(id, motd, "Ekipy, zasady");
}

/* ---------------- Admin ---------------- */

public cmd_AdminList(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;

	new n = 0;
	for (new s = 0; s < MAX_TEAMS; s++)
	{
		if (!g_Uid[s]) continue;
		console_print(id, "[%s] %s | lider: %s <%s> | osoby: %d | strefy: %d | fragi: %d", g_Tag[s], g_Name[s], g_MemName[s][0], g_MemKey[s][0], g_Count[s], zones_held(s), team_total(s));
		n++;
	}
	console_print(id, "[KlasykCS] Ekipy: %d z %d", n, MAX_TEAMS);
	return PLUGIN_HANDLED;
}

public cmd_AdminRemove(id, level, cid)
{
	if (!cmd_access(id, level, cid, 2)) return PLUGIN_HANDLED;

	new tag[32], name[32];
	read_argv(1, tag, charsmax(tag));
	new s = find_tag(tag);
	if (s < 0)
	{
		console_print(id, "[KlasykCS] Nie ma ekipy z tagiem %s. Lista: amx_ekipy", tag);
		return PLUGIN_HANDLED;
	}
	if (id) get_user_name(id, name, charsmax(name));
	else copy(name, charsmax(name), "konsola");
	log_amx("[Ekipy] Admin %s usuwa [%s] %s", name, g_Tag[s], g_Name[s]);
	console_print(id, "[KlasykCS] Usunięto ekipę [%s] %s", g_Tag[s], g_Name[s]);
	tell_team(s, "Admin usunął Waszą ekipę.");
	remove_team(s);
	flush_vault();
	return PLUGIN_HANDLED;
}
