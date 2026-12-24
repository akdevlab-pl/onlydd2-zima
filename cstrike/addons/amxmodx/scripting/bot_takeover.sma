/*
 *  Bot Takeover  1.1.0
 *  Autor: AK-DeVLab
 *  Strona: AK-DevLab.pl
 *
 *  OPIS
 *    Martwy gracz przejmuje zywego bota ze swojej druzyny. Dostaje jego miejsce,
 *    zycie, kamizelke, bron z amunicja, bombe i zestaw do rozbrajania. Bot znika
 *    bez wpisu o fragu i bez zmiany wyniku, a wraca w nastepnej rundzie.
 *    Pierwszenstwo ma bot, ktorego gracz wlasnie oglada.
 *    Bota, ktory jest VIP-em (mapy as_), nie mozna przejac.
 *    Bota mozna tez wybrac z menu, ktore pokazuje zycie, bron i kto ma bombe.
 *    Gracze ogladajacy bota zostaja przelaczeni na tego, kto go przejal.
 *
 *  WYMAGANIA
 *    AMX Mod X 1.9 lub nowszy, moduly: cstrike, fun, fakemeta, hamsandwich
 *    Boty, ktore serwer widzi jako boty. Sprawdzane z YaPB.
 *
 *  UZYCIE
 *    klawisz UZYJ (domyslnie E) po smierci albo na czacie /przejmij, /takeover
 *    /bot, /boty na czacie: menu wyboru bota
 *
 *  CVARY
 *    bot_takeover 1          0 = wylaczone, 1 = wlaczone
 *    bot_takeover_hint 1     1 = podpowiedz na ekranie martwego gracza
 *    bot_takeover_limit 0    ile botow gracz moze przejac w rundzie, 0 = bez limitu
 *    bot_takeover_flag ""    wymagana flaga, np. "t"; przy kilku wystarczy jedna z nich,
 *                            puste = wszyscy
 *
 *  DLA PROGRAMISTOW
 *    forward bot_takeover_pre(id, bot);    PLUGIN_HANDLED = nie pozwol na przejecie
 *    forward bot_takeover_post(id, bot);   gracz id przejal bota
 *
 *  INSTALACJA
 *    1. bot_takeover.amxx do addons/amxmodx/plugins/, wpis w plugins.ini
 *    2. bot_takeover.txt do addons/amxmodx/data/lang/
 *
 *  HISTORIA
 *    1.1.0  limit na runde, wymagana flaga, menu wyboru bota, forwardy, przelaczanie
 *           kamery ogladajacych, przejecie bez dzwiekow podnoszenia broni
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

new const PLUGIN[]  = "Bot Takeover";
new const VERSION[] = "1.1.0";
new const AUTHOR[]  = "AK-DeVLab";

#define TASK_HINT 7000
#define MENU_TIME 15
#define MAX_WPN   32

// m_iJoiningState: gracz wybral juz druzyne i postac
#define STATE_JOINED 0

new const Float:HULL_DUCK_MIN[3] = { -16.0, -16.0, -18.0 };
new const Float:HULL_DUCK_MAX[3] = {  16.0,  16.0,  32.0 };

new bool:g_RoundLive;
new g_HudSync;
new cvEnabled, cvHint, cvLimit, cvFlag;
new g_Used[MAX_PLAYERS + 1];
new g_Menu[MAX_PLAYERS + 1] = { -1, ... };
new g_FwPre, g_FwPost;
new g_MsgSpecHealth;

const PISTOLS = (1 << CSW_P228) | (1 << CSW_ELITE) | (1 << CSW_FIVESEVEN) | (1 << CSW_USP) | (1 << CSW_GLOCK18) | (1 << CSW_DEAGLE);
const NOT_GUNS = (1 << CSW_KNIFE) | (1 << CSW_C4) | (1 << CSW_HEGRENADE) | (1 << CSW_FLASHBANG) | (1 << CSW_SMOKEGRENADE);

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	register_dictionary("bot_takeover.txt");
	create_cvar("bot_takeover_version", VERSION, FCVAR_SERVER | FCVAR_SPONLY);

	cvEnabled = create_cvar("bot_takeover", "1", _, "Przejmowanie botow: 0 = nie, 1 = tak", true, 0.0, true, 1.0);
	cvHint    = create_cvar("bot_takeover_hint", "1", _, "Podpowiedz na ekranie: 0 = nie, 1 = tak", true, 0.0, true, 1.0);
	cvLimit   = create_cvar("bot_takeover_limit", "0", _, "Ile przejec na runde, 0 = bez limitu", true, 0.0);
	cvFlag    = create_cvar("bot_takeover_flag", "", _, "Wymagana flaga, puste = wszyscy");

	register_event("HLTV", "ev_NewRound", "a", "1=0", "2=0");
	register_logevent("ev_RoundEnd", 2, "1=Round_End");
	register_event("TextMsg", "ev_RoundEnd", "a", "2=#Game_will_restart_in", "2=#Game_Commencing");

	register_forward(FM_CmdStart, "fw_CmdStart");

	register_say("/przejmij", "cmd_Take");
	register_say("/takeover", "cmd_Take");
	register_say("/bot", "cmd_Menu");
	register_say("/boty", "cmd_Menu");

	g_FwPre = CreateMultiForward("bot_takeover_pre", ET_STOP, FP_CELL, FP_CELL);
	g_FwPost = CreateMultiForward("bot_takeover_post", ET_IGNORE, FP_CELL, FP_CELL);
	g_MsgSpecHealth = get_user_msgid("SpecHealth2");

	g_HudSync = CreateHudSyncObj();
	g_RoundLive = true;

	set_task(1.0, "task_Hint", TASK_HINT, _, _, "b");
}

register_say(const command[], const handler[])
{
	new line[32];
	formatex(line, charsmax(line), "say %s", command);
	register_clcmd(line, handler);
	formatex(line, charsmax(line), "say_team %s", command);
	register_clcmd(line, handler);
}

public client_putinserver(id) g_Used[id] = 0;

public ev_NewRound()
{
	g_RoundLive = true;
	arrayset(g_Used, 0, sizeof g_Used);
}

public ev_RoundEnd() g_RoundLive = false;

/* ---------------- Kto i kogo ---------------- */

bool:can_take(id)
{
	if (!g_RoundLive || !get_pcvar_num(cvEnabled)) return false;
	if (!is_user_connected(id) || is_user_alive(id) || is_user_bot(id) || is_user_hltv(id)) return false;

	new CsTeams:team = cs_get_user_team(id);
	if (team != CS_TEAM_T && team != CS_TEAM_CT) return false;
	if (get_ent_data(id, "CBasePlayer", "m_iJoiningState") != STATE_JOINED) return false;

	// dopiero gdy skonczyla sie animacja smierci i gracz oglada innych
	return pev(id, pev_iuser1) != 0;
}

bool:has_access(id)
{
	new flags[32];
	get_pcvar_string(cvFlag, flags, charsmax(flags));
	return !flags[0] || (get_user_flags(id) & read_flags(flags)) != 0;
}

bool:under_limit(id)
{
	new limit = get_pcvar_num(cvLimit);
	return limit <= 0 || g_Used[id] < limit;
}

// jak can_take, ale mowi graczowi, dlaczego nie moze
bool:check_take(id)
{
	if (!can_take(id) || !find_bot(id))
		client_print_color(id, print_team_default, "%L", id, "BT_UNAVAILABLE");
	else if (!has_access(id))
		client_print_color(id, print_team_default, "%L", id, "BT_NO_ACCESS");
	else if (!under_limit(id))
		client_print_color(id, print_team_default, "%L", id, "BT_LIMIT", get_pcvar_num(cvLimit));
	else
		return true;
	return false;
}

bool:is_free_bot(id, bot)
{
	return 1 <= bot <= MaxClients && bot != id && is_user_alive(bot) && is_user_bot(bot)
		&& cs_get_user_team(bot) == cs_get_user_team(id) && !cs_get_user_vip(bot);
}

// najpierw ogladany bot, potem pierwszy zywy z druzyny; 0 = nie ma zadnego
find_bot(id)
{
	new watched = pev(id, pev_iuser2);
	if (is_free_bot(id, watched)) return watched;

	for (new i = 1; i <= MaxClients; i++)
		if (is_free_bot(id, i)) return i;
	return 0;
}

/* ---------------- Sterowanie ---------------- */

public fw_CmdStart(id, uc)
{
	if (is_user_alive(id)) return FMRES_IGNORED;
	if (!(get_uc(uc, UC_Buttons) & IN_USE) || (pev(id, pev_oldbuttons) & IN_USE)) return FMRES_IGNORED;
	if (!can_take(id) || !has_access(id) || !under_limit(id)) return FMRES_IGNORED;

	new bot = find_bot(id);
	if (bot) take_bot(id, bot);
	return FMRES_IGNORED;
}

public cmd_Take(id)
{
	if (check_take(id)) take_bot(id, find_bot(id));
	return PLUGIN_HANDLED;
}

public cmd_Menu(id)
{
	if (!check_take(id)) return PLUGIN_HANDLED;

	new text[96], name[32], weapon[32], info[12];
	formatex(text, charsmax(text), "%L", id, "BT_MENU");
	new menu = menu_create(text, "menu_Take");

	for (new bot = 1; bot <= MaxClients; bot++)
	{
		if (!is_free_bot(id, bot)) continue;

		get_user_name(bot, name, charsmax(name));
		describe_weapon(bot, weapon, charsmax(weapon));
		formatex(text, charsmax(text), "%s \y%d HP, %s", name, get_user_health(bot), weapon);
		num_to_str(get_user_userid(bot), info, charsmax(info));
		menu_additem(menu, text, info);
	}

	formatex(text, charsmax(text), "%L", id, "BT_BACK");
	menu_setprop(menu, MPROP_BACKNAME, text);
	formatex(text, charsmax(text), "%L", id, "BT_NEXT");
	menu_setprop(menu, MPROP_NEXTNAME, text);
	formatex(text, charsmax(text), "%L", id, "BT_EXIT");
	menu_setprop(menu, MPROP_EXITNAME, text);
	menu_display(id, menu, 0, MENU_TIME);
	g_Menu[id] = menu;
	return PLUGIN_HANDLED;
}

public menu_Take(id, menu, item)
{
	new userid;
	if (item >= 0)
	{
		new info[12];
		menu_item_getinfo(menu, item, _, info, charsmax(info));
		userid = str_to_num(info);
	}
	menu_destroy(menu);
	if (g_Menu[id] == menu) g_Menu[id] = -1;
	if (!userid || !check_take(id)) return PLUGIN_HANDLED;

	// od otwarcia menu bot mogl zginac albo wyjsc
	new bot = find_player("k", userid);
	if (is_free_bot(id, bot))
		take_bot(id, bot);
	else
		client_print_color(id, print_team_default, "%L", id, "BT_GONE");
	return PLUGIN_HANDLED;
}

// po przejeciu klawiszem E otwarte menu blokowaloby wybor broni cyframi
close_menu(id)
{
	new oldmenu, newmenu;
	if (g_Menu[id] == -1) return;
	if (!player_menu_info(id, oldmenu, newmenu) || newmenu != g_Menu[id]) return;

	menu_cancel(id);
	show_menu(id, 0, "^n", 1);
}

// najlepsza bron bota, np. "AK47 + C4"
describe_weapon(bot, out[], len)
{
	new weapons[MAX_WPN], num, best = CSW_KNIFE;
	get_user_weapons(bot, weapons, num);
	for (new i = 0; i < num; i++)
	{
		if ((1 << weapons[i]) & NOT_GUNS) continue;
		if (best == CSW_KNIFE || (1 << best) & PISTOLS) best = weapons[i];
	}

	new wname[32];
	get_weaponname(best, wname, charsmax(wname));
	strtoupper(wname);
	copy(out, len, wname[7]); // bez "weapon_"
	if (user_has_weapon(bot, CSW_C4)) add(out, len, " + C4");
}

public task_Hint()
{
	if (!get_pcvar_num(cvHint)) return;

	for (new id = 1; id <= MaxClients; id++)
	{
		if (!can_take(id) || !has_access(id) || !under_limit(id)) continue;

		new bot = find_bot(id);
		if (!bot) continue;

		new name[32], weapon[32];
		get_user_name(bot, name, charsmax(name));
		describe_weapon(bot, weapon, charsmax(weapon));
		set_hudmessage(120, 220, 120, -1.0, 0.70, 0, 0.0, 1.1, 0.0, 0.0, -1);
		ShowSyncHudMsg(id, g_HudSync, "%L", id, "BT_HINT", name, get_user_health(bot), weapon);
	}
}

/* ---------------- Przejecie ---------------- */

// wszystkie dzwieki z tej chwili to skutek przejecia: smierc bota i bron na respawnie
public fw_EmitSound() return FMRES_SUPERCEDE;

take_bot(id, bot)
{
	new result;
	ExecuteForward(g_FwPre, result, id, bot);
	if (result >= PLUGIN_HANDLED) return;

	new sound = register_forward(FM_EmitSound, "fw_EmitSound");
	new bool:taken = swap_with_bot(id, bot);
	unregister_forward(FM_EmitSound, sound);
	if (!taken) return;

	g_Used[id]++;
	close_menu(id);
	move_watchers(bot, id);
	ExecuteForward(g_FwPost, result, id, bot);
}

// kto ogladal bota, oglada teraz gracza, wiec kamera nie zostaje na niewidocznym ciele
move_watchers(bot, id)
{
	for (new i = 1; i <= MaxClients; i++)
	{
		if (i == id || i == bot || !is_user_connected(i) || is_user_alive(i)) continue;
		if (pev(i, pev_iuser2) != bot) continue;

		set_ent_data_entity(i, "CBasePlayer", "m_hObserverTarget", id);
		set_pev(i, pev_iuser2, id);
		if (g_MsgSpecHealth && !is_user_bot(i))
		{
			message_begin(MSG_ONE, g_MsgSpecHealth, _, i);
			write_byte(get_user_health(id));
			write_byte(id);
			message_end();
		}
	}
}

bool:swap_with_bot(id, bot)
{
	new Float:origin[3], Float:angles[3], Float:velocity[3], Float:health;
	pev(bot, pev_origin, origin);
	pev(bot, pev_v_angle, angles);
	pev(bot, pev_velocity, velocity);
	pev(bot, pev_health, health);
	new bool:duck = bool:(pev(bot, pev_flags) & FL_DUCKING);

	new CsArmorType:armorType, armor = cs_get_user_armor(bot, armorType);
	new bool:defuser = bool:cs_get_user_defuse(bot);
	new bool:shield = bool:cs_get_user_shield(bot);
	new active = get_user_weapon(bot);
	new frags = get_user_frags(bot), deaths = cs_get_user_deaths(bot);

	new weapons[MAX_WPN], num;
	new clip[MAX_WPN], silen[MAX_WPN], burst[MAX_WPN], bp[MAX_WPN];
	get_user_weapons(bot, weapons, num);

	new wname[32], ent;
	for (new i = 0; i < num; i++)
	{
		get_weaponname(weapons[i], wname, charsmax(wname));
		ent = fm_find_weapon(bot, wname);
		if (ent && has_clip(weapons[i]))
		{
			clip[i] = cs_get_weapon_ammo(ent);
			silen[i] = cs_get_weapon_silen(ent);
			burst[i] = cs_get_weapon_burst(ent);
		}
		if (has_bpammo(weapons[i])) bp[i] = cs_get_user_bpammo(bot, weapons[i]);
	}

	// najpierw gracz wraca do gry, dopiero potem ginie bot - inaczej runda moglaby sie skonczyc
	ExecuteHamB(Ham_CS_RoundRespawn, id);
	if (!is_user_alive(id)) return false;

	// bot oddaje wszystko, zeby nic po nim nie wypadlo
	strip_user_weapons(bot);
	cs_set_user_defuse(bot, 0);
	set_pev(bot, pev_solid, SOLID_NOT);
	set_pev(bot, pev_effects, pev(bot, pev_effects) | EF_NODRAW);
	user_silentkill(bot, 1);
	set_user_frags(bot, frags);
	cs_set_user_deaths(bot, deaths);

	strip_user_weapons(id);
	set_ent_data(id, "CBasePlayer", "m_bHasPrimary", false);

	if (shield) give_item(id, "weapon_shield");
	for (new i = 0; i < num; i++)
	{
		get_weaponname(weapons[i], wname, charsmax(wname));
		give_item(id, wname);
		if (weapons[i] == CSW_C4)
		{
			cs_set_user_plant(id, 1, 1);
			continue;
		}

		ent = fm_find_weapon(id, wname);
		if (ent && has_clip(weapons[i]))
		{
			cs_set_weapon_ammo(ent, clip[i]);
			if (weapons[i] == CSW_M4A1 || weapons[i] == CSW_USP) cs_set_weapon_silen(ent, silen[i], 0);
			if (weapons[i] == CSW_GLOCK18 || weapons[i] == CSW_FAMAS) cs_set_weapon_burst(ent, burst[i]);
		}
		if (has_bpammo(weapons[i])) cs_set_user_bpammo(id, weapons[i], bp[i]);
	}
	if (active)
	{
		get_weaponname(active, wname, charsmax(wname));
		if (wname[0]) engclient_cmd(id, wname);
	}

	set_pev(id, pev_health, health);
	cs_set_user_armor(id, armor, armorType);
	if (defuser) cs_set_user_defuse(id, 1);

	if (duck)
	{
		set_pev(id, pev_flags, pev(id, pev_flags) | FL_DUCKING);
		engfunc(EngFunc_SetSize, id, HULL_DUCK_MIN, HULL_DUCK_MAX);
	}
	engfunc(EngFunc_SetOrigin, id, origin);
	set_pev(id, pev_velocity, velocity);
	angles[2] = 0.0;
	set_pev(id, pev_v_angle, angles);
	set_pev(id, pev_angles, angles);
	set_pev(id, pev_fixangle, 1);

	ClearSyncHud(id, g_HudSync);

	new name[32], botname[32];
	get_user_name(id, name, charsmax(name));
	get_user_name(bot, botname, charsmax(botname));
	client_print_color(0, id, "%L", LANG_PLAYER, "BT_TAKEN", name, botname);
	log_amx("%s takes over bot %s (HP %.0f, weapon %d)", name, botname, health, active);
	return true;
}

bool:has_clip(w)
{
	return w != CSW_KNIFE && w != CSW_C4 && w != CSW_HEGRENADE && w != CSW_FLASHBANG && w != CSW_SMOKEGRENADE;
}

bool:has_bpammo(w)
{
	return w != CSW_KNIFE && w != CSW_C4;
}

fm_find_weapon(id, const wname[])
{
	new ent = -1;
	while ((ent = engfunc(EngFunc_FindEntityByString, ent, "classname", wname)) > 0)
		if (pev(ent, pev_owner) == id) return ent;
	return 0;
}
