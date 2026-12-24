/*
 * KlasykCS.pl - Dodatki: licznik bomby, brak oslepiania druzyny, obrazenia,
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 * limit pingu, menu serwera, regulamin, ogloszenia
 * Wymaga: AMX Mod X 1.10, moduly: cstrike, csx, fakemeta, hamsandwich
 */

#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <csx>
#include <fakemeta>
#include <hamsandwich>

#define PLUGIN  "KlasykCS Dodatki"
#define VERSION "1.1"
#define AUTHOR  "AK-DeVLab"

#define TAG "^4[KlasykCS]^1"

#define TASK_BOMB   2000
#define TASK_PING   3000
#define TASK_AD     4000
#define TASK_WELCOME 5000

new g_MaxPlayers;
new g_SyncBomb, g_SyncDmgDealt, g_SyncDmgTaken;
new g_BombTime;
new g_Flasher;
new g_PingStrikes[33];
new g_AdIndex;

new cvBombTimer, cvNoTeamFlash, cvDmg, cvPingLimit, cvPingChecks, cvAdTime, cvSite, cvFb, cvIp;

new const g_Ads[][] = {
	"Wpisz ^4/menu^1, żeby otworzyć menu serwera.",
	"Sprawdź swoją rangę: ^4/rank^1, najlepszych graczy: ^4/top15^1.",
	"Dołącz do naszej grupy na Facebooku: ^4%s^1",
	"Regulamin serwera: ^4/regulamin^1. Szanuj innych graczy!",
	"Podoba Ci się serwer? Dodaj ^4%s^1 do ulubionych!",
	"Wyzeruj wynik komendą ^4/rs^1, a HUD przełączysz komendą ^4/hud^1."
};

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvBombTimer   = register_cvar("klasyk_bomb_timer", "1");
	cvNoTeamFlash = register_cvar("klasyk_no_team_flash", "1");
	cvDmg         = register_cvar("klasyk_damage_hud", "1");
	cvPingLimit   = register_cvar("klasyk_ping_limit", "150");
	cvPingChecks  = register_cvar("klasyk_ping_checks", "6");
	cvAdTime      = register_cvar("klasyk_ad_time", "150");
	cvSite        = register_cvar("klasyk_site", "KlasykCS.pl");
	cvIp          = register_cvar("klasyk_ip", "wpisz-ip-serwera");
	cvFb          = register_cvar("klasyk_fb", "facebook.com/groups/counterstrikepl");

	register_logevent("ev_RoundStart", 2, "1=Round_Start");
	register_logevent("ev_RoundEnd", 2, "1=Round_End");

	RegisterHam(Ham_Think, "grenade", "fw_GrenadeThink", 0);
	register_message(get_user_msgid("ScreenFade"), "msg_ScreenFade");

	register_clcmd("say /menu", "cmd_Menu");
	register_clcmd("say menu", "cmd_Menu");
	register_clcmd("say_team /menu", "cmd_Menu");
	register_clcmd("say /regulamin", "cmd_Rules");
	register_clcmd("say /zasady", "cmd_Rules");
	register_clcmd("say /fb", "cmd_Fb");
	register_clcmd("say /admin", "cmd_Admins");
	register_clcmd("say /admins", "cmd_Admins");

	g_SyncBomb     = CreateHudSyncObj();
	g_SyncDmgDealt = CreateHudSyncObj();
	g_SyncDmgTaken = CreateHudSyncObj();
	g_MaxPlayers   = get_maxplayers();

	set_task(10.0, "task_Ping", TASK_PING, _, _, "b");
	set_task(30.0, "task_Ad", TASK_AD);
}

public client_putinserver(id)
{
	g_PingStrikes[id] = 0;
	if (!is_user_bot(id) && !is_user_hltv(id))
		set_task(8.0, "task_Welcome", id + TASK_WELCOME);
}

public client_disconnected(id)
{
	remove_task(id + TASK_WELCOME);
	g_PingStrikes[id] = 0;
	if (g_Flasher == id) g_Flasher = 0;
}

public task_Welcome(taskid)
{
	new id = taskid - TASK_WELCOME;
	if (!is_user_connected(id)) return;

	new name[32], site[32];
	get_user_name(id, name, charsmax(name));
	get_pcvar_string(cvSite, site, charsmax(site));
	client_print_color(id, print_team_default, "%s Witaj ^3%s^1 na ^4%s [ONLY DD2]^1! Klasyczny CS 1.6, de_dust2 24/7.", TAG, name, site);
	client_print_color(id, print_team_default, "%s Wpisz ^4/menu^1, żeby zobaczyć komendy serwera.", TAG);
}

/* ---------------- Licznik bomby ---------------- */

public bomb_planted(planter)
{
	if (!get_pcvar_num(cvBombTimer)) return;
	g_BombTime = get_cvar_num("mp_c4timer");
	remove_task(TASK_BOMB);
	set_task(1.0, "task_Bomb", TASK_BOMB, _, _, "a", g_BombTime);
	show_bomb();
}

public bomb_defused(defuser)  remove_task(TASK_BOMB);
public bomb_explode(planter, defuser) remove_task(TASK_BOMB);

public task_Bomb()
{
	g_BombTime--;
	if (g_BombTime <= 0)
	{
		remove_task(TASK_BOMB);
		return;
	}
	show_bomb();
}

show_bomb()
{
	new r = 255, g = 200, b = 0;
	if (g_BombTime <= 10) { g = 40; }
	else if (g_BombTime <= 20) { g = 120; }

	set_hudmessage(r, g, b, -1.0, 0.82, 0, 0.0, 1.05, 0.0, 0.0, -1);
	ShowSyncHudMsg(0, g_SyncBomb, "C4: %d s", g_BombTime);
}

public ev_RoundStart()
{
	remove_task(TASK_BOMB);
	g_Flasher = 0;
}

public ev_RoundEnd()
{
	remove_task(TASK_BOMB);
}

/* ---------------- Brak oslepiania druzyny ---------------- */

public fw_GrenadeThink(ent)
{
	if (!get_pcvar_num(cvNoTeamFlash) || !pev_valid(ent)) return HAM_IGNORED;

	// granat wybucha w tej klatce
	new Float:dmgtime;
	pev(ent, pev_dmgtime, dmgtime);
	if (dmgtime > get_gametime()) return HAM_IGNORED;

	new model[32];
	pev(ent, pev_model, model, charsmax(model));
	if (!equal(model, "models/w_flashbang.mdl")) return HAM_IGNORED;

	new owner = pev(ent, pev_owner);
	g_Flasher = (owner >= 1 && owner <= g_MaxPlayers && is_user_connected(owner)) ? owner : 0;
	return HAM_IGNORED;
}

public msg_ScreenFade(msgid, dest, id)
{
	if (!get_pcvar_num(cvNoTeamFlash) || !g_Flasher) return PLUGIN_CONTINUE;
	if (id < 1 || id > g_MaxPlayers || id == g_Flasher) return PLUGIN_CONTINUE;
	if (!is_user_connected(g_Flasher) || !is_user_alive(id)) return PLUGIN_CONTINUE;

	// tylko pelne oslepienie od flasha (alpha 255, biale)
	if (get_msg_arg_int(4) != 255 || get_msg_arg_int(5) != 255 || get_msg_arg_int(6) != 255) return PLUGIN_CONTINUE;
	if (get_msg_arg_int(7) < 200) return PLUGIN_CONTINUE;

	if (cs_get_user_team(id) == cs_get_user_team(g_Flasher))
		return PLUGIN_HANDLED;

	return PLUGIN_CONTINUE;
}

/* ---------------- Obrazenia ---------------- */

public client_damage(attacker, victim, damage, wpnindex, hitplace, TA)
{
	if (!get_pcvar_num(cvDmg)) return;

	if (attacker >= 1 && attacker <= g_MaxPlayers && attacker != victim && is_user_connected(attacker))
	{
		set_hudmessage(0, 160, 255, -1.0, 0.55, 2, 0.1, 2.0, 0.02, 0.02, -1);
		ShowSyncHudMsg(attacker, g_SyncDmgDealt, "%d", damage);
	}
	if (victim >= 1 && victim <= g_MaxPlayers && is_user_connected(victim))
	{
		set_hudmessage(255, 40, 40, 0.45, 0.50, 2, 0.1, 2.0, 0.02, 0.02, -1);
		ShowSyncHudMsg(victim, g_SyncDmgTaken, "%d", damage);
	}
}

/* ---------------- Limit pingu ---------------- */

public task_Ping()
{
	new limit = get_pcvar_num(cvPingLimit);
	if (limit <= 0) return;

	new checks = get_pcvar_num(cvPingChecks);
	new ping, loss;

	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id)) continue;
		if (get_user_flags(id) & ADMIN_IMMUNITY) continue;

		get_user_ping(id, ping, loss);
		if (ping > limit)
		{
			g_PingStrikes[id]++;
			if (g_PingStrikes[id] >= checks)
			{
				new name[32];
				get_user_name(id, name, charsmax(name));
				server_cmd("kick #%d ^"Za wysoki ping (limit %d ms)^"", get_user_userid(id), limit);
				client_print_color(0, print_team_default, "%s ^3%s^1 został wyrzucony za zbyt wysoki ping.", TAG, name);
				g_PingStrikes[id] = 0;
			}
			else if (g_PingStrikes[id] == checks - 2)
			{
				client_print_color(id, print_team_red, "%s ^3Masz za wysoki ping (%d ms, limit %d).^1 Za chwilę zostaniesz wyrzucony.", TAG, ping, limit);
			}
		}
		else if (g_PingStrikes[id] > 0)
		{
			g_PingStrikes[id]--;
		}
	}
}

/* ---------------- Ogloszenia ---------------- */

public task_Ad()
{
	new site[32], fb[64];
	get_pcvar_string(cvSite, site, charsmax(site));
	get_pcvar_string(cvFb, fb, charsmax(fb));

	new msg[192];
	if (g_AdIndex == 2)
		formatex(msg, charsmax(msg), g_Ads[g_AdIndex], fb);
	else if (g_AdIndex == 4)
	{
		new ip[32];
		get_pcvar_string(cvIp, ip, charsmax(ip));
		formatex(msg, charsmax(msg), g_Ads[g_AdIndex], ip);
	}
	else
		copy(msg, charsmax(msg), g_Ads[g_AdIndex]);

	client_print_color(0, print_team_default, "%s %s", TAG, msg);

	g_AdIndex = (g_AdIndex + 1) % sizeof g_Ads;

	new Float:t = get_pcvar_float(cvAdTime);
	if (t < 30.0) t = 30.0;
	set_task(t, "task_Ad", TASK_AD);
}

/* ---------------- Menu ---------------- */

public cmd_Menu(id)
{
	new menu = menu_create("\yKlasykCS.pl \w[ONLY DD2]^n\dMenu serwera", "menu_Handler");

	menu_additem(menu, "Moja ranga \d(/rank)", "1");
	menu_additem(menu, "Moje statystyki \d(/staty)", "2");
	menu_additem(menu, "TOP 15 \d(/top15)", "3");
	menu_additem(menu, "Lista stopni \d(/rangi)", "4");
	menu_additem(menu, "Wyzeruj wynik \d(/rs)", "5");
	menu_additem(menu, "Włącz/wyłącz HUD \d(/hud)", "6");
	menu_additem(menu, "Regulamin \d(/regulamin)", "7");
	menu_additem(menu, "Admini online \d(/admin)", "8");

	menu_setprop(menu, MPROP_EXITNAME, "Wyjdź");
	menu_setprop(menu, MPROP_BACKNAME, "Wstecz");
	menu_setprop(menu, MPROP_NEXTNAME, "Dalej");
	menu_display(id, menu);
	return PLUGIN_HANDLED;
}

public menu_Handler(id, menu, item)
{
	if (item == MENU_EXIT || !is_user_connected(id))
	{
		menu_destroy(menu);
		return PLUGIN_HANDLED;
	}

	new info[4], access, callback;
	menu_item_getinfo(menu, item, access, info, charsmax(info), _, _, callback);
	menu_destroy(menu);

	switch (str_to_num(info))
	{
		case 1: amxclient_cmd(id, "say", "/rank");
		case 2: amxclient_cmd(id, "say", "/staty");
		case 3: amxclient_cmd(id, "say", "/top15");
		case 4: amxclient_cmd(id, "say", "/rangi");
		case 5: amxclient_cmd(id, "say", "/rs");
		case 6: amxclient_cmd(id, "say", "/hud");
		case 7: cmd_Rules(id);
		case 8: cmd_Admins(id);
	}
	return PLUGIN_HANDLED;
}

public cmd_Rules(id)
{
	new motd[2048], len;
	len = formatex(motd, charsmax(motd), "<html><head><meta charset=^"utf-8^"><style>body{background:#14161a;color:#e8dcc0;font-family:Verdana;font-size:13px;line-height:1.5}h2{color:#e0b050}li{margin:4px 0}</style></head><body>");
	len += formatex(motd[len], charsmax(motd) - len, "<h2>Regulamin KlasykCS.pl [ONLY DD2]</h2><ol>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Zakaz używania cheatów, skryptów i bugów mapy. Kara: ban permanentny.</li>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Szanuj innych graczy. Zakaz wyzwisk, rasizmu i obrażania rodziny.</li>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Zakaz reklamowania innych serwerów i stron.</li>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Zakaz spamowania na czacie i na mikrofonie (puszczanie muzyki, krzyki).</li>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Zakaz celowego zabijania drużyny i blokowania jej (team kill, team block).</li>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Nicki obraźliwe lub podszywające się pod admina będą zmieniane albo banowane.</li>");
	len += formatex(motd[len], charsmax(motd) - len, "<li>Decyzje admina są ostateczne. Odwołania składaj na grupie na Facebooku.</li>");
	len += formatex(motd[len], charsmax(motd) - len, "</ol><p>Miłej gry!</p></body></html>");
	show_motd(id, motd, "Regulamin");
	return PLUGIN_HANDLED;
}

public cmd_Fb(id)
{
	new fb[64];
	get_pcvar_string(cvFb, fb, charsmax(fb));
	client_print_color(id, print_team_default, "%s Nasza grupa: ^4%s", TAG, fb);
	return PLUGIN_HANDLED;
}

native bool:klasyk_is_silent_admin(id);   // klasykcs_admin, opcjonalnie

public plugin_natives() set_native_filter("native_filter");

public native_filter(const name[], index, trap)
	return (!trap && equal(name, "klasyk_is_silent_admin")) ? PLUGIN_HANDLED : PLUGIN_CONTINUE;

bool:is_silent(id)
	return LibraryExists("klasykcs_admin", LibType_Library) && klasyk_is_silent_admin(id);

public cmd_Admins(id)
{
	new list[192], len, name[32], count, bool:staff = bool:(get_user_flags(id) & ADMIN_KICK);
	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (!is_user_connected(i) || !(get_user_flags(i) & ADMIN_KICK)) continue;
		// cichego admina widza na liscie tylko inni admini
		new bool:silent = is_silent(i);
		if (silent && !staff) continue;
		get_user_name(i, name, charsmax(name));
		len += formatex(list[len], charsmax(list) - len, "%s%s%s", count ? ", " : "", name, silent ? " (cichy)" : "");
		count++;
	}

	if (count)
		client_print_color(id, print_team_default, "%s Admini online: ^4%s", TAG, list);
	else
		client_print_color(id, print_team_default, "%s Brak adminów online. Zgłoszenia na grupie FB: ^4/fb", TAG);
	return PLUGIN_HANDLED;
}
