/*
 *  Kill Assist  1.0.1
 *  Autor: AK-DeVLab
 *  Strona: AK-DevLab.pl
 *
 *  OPIS
 *    Nagradza gracza, ktory mocno zranil wroga, choc dobil go ktos z jego druzyny.
 *    Na liscie zabojstw widac wtedy "zabojca + pomocnik".
 *    Nick zabojcy na serwerze sie nie zmienia. Podmieniona nazwe dostaja tylko gry
 *    graczy, na czas jednego wpisu, wiec admini, bany, rezerwacje i statystyki
 *    zapisywane po nicku dzialaja normalnie.
 *
 *  WYMAGANIA
 *    AMX Mod X 1.9 lub nowszy, moduly: cstrike, fun, fakemeta, hamsandwich
 *
 *  CVARY
 *    kill_assist 1            0 = wylaczone, 1 = wlaczone
 *    kill_assist_damage 50    ile HP trzeba zabrac ofierze, zeby zaliczyc asyste
 *    kill_assist_frags 1      ile fragow za asyste, 0 = bez fragow
 *    kill_assist_money 300    ile pieniedzy za asyste, 0 = bez pieniedzy
 *    kill_assist_alive 0      1 = asyste dostaje tylko zywy gracz
 *    kill_assist_show "a"     gdzie pokazac asyste, litery mozna laczyc:
 *                             a = lista zabojstw, b = czat, c = napis HUD
 *    kill_assist_log 0        1 = zapisuj kazda asyste w logu AMXX
 *
 *  DLA PROGRAMISTOW
 *    forward kill_assist_post(assister, killer, victim, damage);
 *
 *  INSTALACJA
 *    1. kill_assist.amxx do addons/amxmodx/plugins/, wpis w plugins.ini
 *    2. kill_assist.txt do addons/amxmodx/data/lang/
 *
 *  PODZIEKOWANIA
 *    Pomysl i wzor zachowania: "Kill assist (for CS)", autor Digi. Kod jest napisany od nowa.
 *
 *  HISTORIA
 *    1.0.1  zapis asyst w logu (kill_assist_log)
 *    1.0.0  pierwsza wersja
 *
 *  LICENCJA
 *    GNU GPL v2 lub nowsza
 */

#include <amxmodx>
#include <cstrike>
#include <fun>
#include <fakemeta>
#include <hamsandwich>

#pragma semicolon 1

new const PLUGIN[]  = "Kill Assist";
new const VERSION[] = "1.0.1";
new const AUTHOR[]  = "AK-DeVLab";

#define SHOW_FEED (1 << 0)
#define SHOW_CHAT (1 << 1)
#define SHOW_HUD  (1 << 2)

#define MAX_MONEY 16000

// nazwa gracza w grze ma najwyzej 31 bajtow, " + " zajmuje 3
#define NAMES_ROOM 28

new cvEnabled, cvDamage, cvFrags, cvMoney, cvAlive, cvShow, cvLog;
new g_MaxMoney;
new g_Forward;
new g_HudSync;

new Float:g_Damage[MAX_PLAYERS + 1][MAX_PLAYERS + 1]; // [ofiara][atakujacy]
new Float:g_HealthBefore[MAX_PLAYERS + 1];

// asysta przy zabojstwie, ktore wlasnie trwa
new g_Assister, g_Killer, g_Victim;
new g_FeedDest = -1; // jak wyslano DeathMsg z podmieniona nazwa, -1 = nie bylo
new bool:g_InfoFlip[MAX_PLAYERS + 1];

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	register_dictionary("kill_assist.txt");
	create_cvar("kill_assist_version", VERSION, FCVAR_SERVER | FCVAR_SPONLY);

	cvEnabled = create_cvar("kill_assist", "1", _, "Asysty: 0 = nie, 1 = tak", true, 0.0, true, 1.0);
	cvDamage  = create_cvar("kill_assist_damage", "50", _, "Ile HP trzeba zabrac ofierze", true, 1.0);
	cvFrags   = create_cvar("kill_assist_frags", "1", _, "Fragi za asyste, 0 = brak", true, 0.0);
	cvMoney   = create_cvar("kill_assist_money", "300", _, "Pieniadze za asyste, 0 = brak", true, 0.0);
	cvAlive   = create_cvar("kill_assist_alive", "0", _, "1 = asysta tylko dla zywych", true, 0.0, true, 1.0);
	cvShow    = create_cvar("kill_assist_show", "a", _, "a = lista zabojstw, b = czat, c = HUD");
	cvLog     = create_cvar("kill_assist_log", "0", _, "1 = zapis asyst w logu", true, 0.0, true, 1.0);

	RegisterHamPlayer(Ham_Spawn, "ham_SpawnPost", 1);
	RegisterHamPlayer(Ham_TakeDamage, "ham_DamagePre", 0);
	RegisterHamPlayer(Ham_TakeDamage, "ham_DamagePost", 1);
	RegisterHamPlayer(Ham_Killed, "ham_KilledPre", 0);
	RegisterHamPlayer(Ham_Killed, "ham_KilledPost", 1);
	register_message(get_user_msgid("DeathMsg"), "msg_Death");

	g_Forward = CreateMultiForward("kill_assist_post", ET_IGNORE, FP_CELL, FP_CELL, FP_CELL, FP_CELL);
	g_HudSync = CreateHudSyncObj();
}

public plugin_cfg() g_MaxMoney = get_cvar_pointer("mp_maxmoney"); // jest tylko w ReGameDLL

public client_disconnected(id)
{
	forget_victim(id);
	for (new i = 1; i <= MaxClients; i++) g_Damage[i][id] = 0.0;
}

forget_victim(id)
{
	for (new i = 1; i <= MaxClients; i++) g_Damage[id][i] = 0.0;
}

/* ---------------- Obrazenia ---------------- */

public ham_SpawnPost(id)
{
	if (is_user_alive(id)) forget_victim(id);
}

public ham_DamagePre(victim)
{
	pev(victim, pev_health, g_HealthBefore[victim]);
}

// liczy sie ubytek zycia, juz po kamizelce
public ham_DamagePost(victim, inflictor, attacker)
{
	if (!is_enemy(attacker, victim) || !is_user_alive(victim)) return;

	new Float:health;
	pev(victim, pev_health, health);
	if (health < g_HealthBefore[victim]) g_Damage[victim][attacker] += g_HealthBefore[victim] - health;
}

bool:is_enemy(attacker, victim)
{
	return 1 <= attacker <= MaxClients && attacker != victim && is_user_connected(attacker)
		&& cs_get_user_team(attacker) != cs_get_user_team(victim);
}

/* ---------------- Zabojstwo ---------------- */

public ham_KilledPre(victim, killer)
{
	g_Assister = 0;
	g_FeedDest = -1;
	if (!get_pcvar_num(cvEnabled) || !is_enemy(killer, victim)) return;

	g_Assister = find_assister(victim, killer);
	g_Killer = killer;
	g_Victim = victim;
}

// najwiecej obrazen wsrod kolegow zabojcy; 0 = nikt nie pomogl
find_assister(victim, killer)
{
	new best, Float:most = float(get_pcvar_num(cvDamage));
	new bool:aliveOnly = bool:get_pcvar_num(cvAlive);
	new CsTeams:team = cs_get_user_team(killer);

	for (new i = 1; i <= MaxClients; i++)
	{
		if (i == killer || g_Damage[victim][i] < most || (best && g_Damage[victim][i] == most)) continue;
		if (!is_user_connected(i) || cs_get_user_team(i) != team) continue;
		if (aliveOnly && !is_user_alive(i)) continue;
		best = i;
		most = g_Damage[victim][i];
	}
	return best;
}

public ham_KilledPost(victim)
{
	new assister = g_Assister, killer = g_Killer;
	if (!assister || victim != g_Victim) return;
	g_Assister = 0;

	if (g_FeedDest != -1) restore_name(killer);

	new damage = floatround(g_Damage[victim][assister]);
	forget_victim(victim);
	give_reward(assister);
	show_text(assister, killer, victim, damage);
	if (get_pcvar_num(cvLog)) log_assist(assister, killer, victim, damage);

	new result;
	ExecuteForward(g_Forward, result, assister, killer, victim, damage);
}

give_reward(id)
{
	new frags = get_pcvar_num(cvFrags);
	if (frags)
	{
		set_user_frags(id, get_user_frags(id) + frags);
		cs_set_user_deaths(id, cs_get_user_deaths(id)); // odswieza tabele wynikow
	}

	new bonus = get_pcvar_num(cvMoney);
	if (bonus)
	{
		new limit = g_MaxMoney ? get_pcvar_num(g_MaxMoney) : MAX_MONEY;
		new money = cs_get_user_money(id);
		if (money < limit) cs_set_user_money(id, min(money + bonus, limit));
	}
}

show_text(assister, killer, victim, damage)
{
	new show = show_flags();
	if (!(show & (SHOW_CHAT | SHOW_HUD))) return;

	new name[3][MAX_NAME_LENGTH];
	get_user_name(killer, name[0], charsmax(name[]));
	get_user_name(assister, name[1], charsmax(name[]));
	get_user_name(victim, name[2], charsmax(name[]));

	if (show & SHOW_CHAT)
		client_print_color(0, print_team_default, "%L", LANG_PLAYER, "KA_CHAT", name[0], name[1], name[2], damage);
	if (show & SHOW_HUD)
	{
		set_hudmessage(255, 155, 0, 0.6, 0.2, 0, 0.0, 3.0, 0.1, 0.5, -1);
		ShowSyncHudMsg(0, g_HudSync, "%L", LANG_PLAYER, "KA_HUD", name[0], name[1], name[2]);
	}
}

log_assist(assister, killer, victim, damage)
{
	new name[3][MAX_NAME_LENGTH];
	get_user_name(killer, name[0], charsmax(name[]));
	get_user_name(assister, name[1], charsmax(name[]));
	get_user_name(victim, name[2], charsmax(name[]));
	log_amx("%s + %s killed %s (assist: %d HP, kill feed: %s)", name[0], name[1], name[2], damage, g_FeedDest != -1 ? "yes" : "no");
}

show_flags()
{
	new text[8];
	get_pcvar_string(cvShow, text, charsmax(text));
	return read_flags(text);
}

/* ---------------- Lista zabojstw ---------------- */

// Gra kopiuje nazwe w chwili, gdy dostaje DeathMsg. Tuz przed nim wysylamy jej wspolna
// nazwe, a zaraz po nim prawdziwa. Sam DeathMsg idzie bez zmian.
public msg_Death(msgid, dest, receiver)
{
	if (!g_Assister || get_msg_arg_int(1) != g_Killer || get_msg_arg_int(2) != g_Victim) return;
	if (!(show_flags() & SHOW_FEED)) return;

	new name[MAX_NAME_LENGTH];
	join_names(g_Killer, g_Assister, name, charsmax(name));
	send_name(g_Killer, name, dest, receiver);
	g_FeedDest = dest;
}

restore_name(id)
{
	new name[MAX_NAME_LENGTH];
	get_user_name(id, name, charsmax(name));

	// ta sama droga co DeathMsg, inaczej prawdziwa nazwa moglaby dojsc przed nim
	if (g_FeedDest == MSG_ONE || g_FeedDest == MSG_ONE_UNRELIABLE)
	{
		for (new i = 1; i <= MaxClients; i++)
			if (is_user_connected(i) && !is_user_bot(i)) send_name(id, name, g_FeedDest, i);
	}
	else send_name(id, name, g_FeedDest, 0);

	// zmiana ukrytego pola sprawia, ze silnik sam rozsyla pelne dane gracza
	g_InfoFlip[id] = !g_InfoFlip[id];
	set_user_info(id, "_ka", g_InfoFlip[id] ? "1" : "0");
}

send_name(id, const name[], dest, receiver)
{
	new info[192], value[64];
	formatex(info, charsmax(info), "\name\%s", name);

	new const KEYS[][] = { "model", "topcolor", "bottomcolor", "*sid" };
	for (new i = 0; i < sizeof KEYS; i++)
	{
		get_user_info(id, KEYS[i], value, charsmax(value));
		if (value[0]) format(info, charsmax(info), "%s\%s\%s", info, KEYS[i], value);
	}

	message_begin(dest, SVC_UPDATEUSERINFO, _, receiver);
	write_byte(id - 1);
	write_long(get_user_userid(id));
	write_string(info);
	for (new i = 0; i < 16; i++) write_byte(0); // skrot klucza, prawdziwy dosyla silnik
	message_end();
}

// krotszy nick zostaje caly, jesli sie da, a przycinany jest dluzszy
join_names(first, second, out[], len)
{
	new a[MAX_NAME_LENGTH], b[MAX_NAME_LENGTH];
	new lenA = get_user_name(first, a, charsmax(a));
	new lenB = get_user_name(second, b, charsmax(b));

	if (lenA + lenB > NAMES_ROOM)
	{
		new half = NAMES_ROOM / 2;
		if (lenA <= half) cut_name(b, NAMES_ROOM - lenA);
		else if (lenB <= half) cut_name(a, NAMES_ROOM - lenB);
		else
		{
			cut_name(a, half);
			cut_name(b, half);
		}
	}
	formatex(out, len, "%s + %s", a, b);
}

// nie przecina znakow zapisanych na kilku bajtach, np. polskich liter
cut_name(name[], len)
{
	while (len > 0 && (name[len] & 0xC0) == 0x80) len--;
	name[len] = 0;
}
