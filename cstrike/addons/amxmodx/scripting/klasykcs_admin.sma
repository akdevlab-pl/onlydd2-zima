/*
 * KlasykCS.pl - Menu admina: najpierw gracz, potem akcja
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 * Komendy: amxmodmenu, amx_menu, say /am, say /cichy (cichy admin)
 *          amx_ssban <minuty> <gracz> <powod> - zrzuty ekranu, potem ban
 * Wymaga: AMX Mod X 1.10, moduly: cstrike, engine, fakemeta, fun
 * W plugins.ini musi stac PRZED menufront.amxx (przejmuje jego komendy)
 * i przed klasykcs_rangi.amxx (blokuje czat wyciszonych).
 */

#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <engine>
#include <fakemeta>
#include <fun>

#define PLUGIN  "KlasykCS Admin"
#define VERSION "1.3"
#define AUTHOR  "AK-DeVLab"

#define TAG "^4[KlasykCS]^1"
#define MENU_NAME "KlasykAdmin"
#define PER_PAGE 7
#define TASK_UNGAG 7000
#define TASK_SS    7100
#define TASK_FLED  7200
#define TASK_ACT   7300

#define SS_COUNT 3      // ile zrzutow ekranu przed banem
#define SS_DELAY 1.0    // odstep w sekundach

enum
{
	S_MAIN, S_PLAYERS, S_ACTION, S_KICK, S_BANTIME, S_BANREASON,
	S_GAG, S_SLAP, S_TEAM, S_TOOLS, S_RESTART
};

new const g_Reasons[][] = {
	"Cheaty",
	"Wyzwiska",
	"Reklama",
	"Team kill / team block",
	"Podszywanie się",
	"Spam",
	"Utrudnianie gry"
};

new const g_BanMin[]    = { 30, 120, 1440, 10080, 43200, 0 };
new const g_BanName[][] = { "30 minut", "2 godziny", "1 dzień", "7 dni", "30 dni", "Na zawsze" };

new const g_GagMin[]    = { 5, 15, 30, 0 };
new const g_GagName[][] = { "5 minut", "15 minut", "30 minut", "Do końca mapy" };

new const g_SlapDmg[] = { 0, 1, 5, 10, 25 };

new const g_ToolName[][] = {
	"Ustawienia serwera (cvary)",
	"Komendy serwera",
	"Konfiguracje",
	"Pauza pluginów",
	"Głosy (speech)"
};
new const g_ToolCmd[][] = {
	"amx_cvarmenu", "amx_cmdmenu", "amx_cfgmenu",
	"amx_pausecfgmenu", "amx_speechmenu"
};
new const g_ToolFlag[] = {
	ADMIN_CVAR, ADMIN_MENU, ADMIN_MENU, ADMIN_CFG, ADMIN_MENU
};

new g_State[33], g_Page[33];
new g_List[33][33], g_ListNum[33];
new g_Target[33];       // userid wybranego gracza
new g_BanSel[33];
new g_WriteBan[33];     // wpisywany powod: 0 - kick, 1 - ban
new bool:g_Gagged[33];
new bool:g_Balance;
new Trie:g_GagEnd;      // SteamID -> czas konca (0 = do konca mapy)
new g_MaxPlayers;
new cvBanFormat;

new bool:g_MenuSS[33];  // admin wybral "SS + ban" zamiast zwyklego bana
new g_SSStep[33];       // cel: 0 - nic, 1..SS_COUNT - zrzuty, potem ban
new g_SSAdmin[33];      // cel: userid admina
new g_SSMin[33];
new g_SSReason[33][64];

// Cichy admin: gracze nie widza, ze na serwerze gra admin
new bool:g_Silent[33];
new Trie:g_SilentKeys;      // SteamID adminow z wlaczonym trybem, zapisane w pliku
new g_SilentFile[128];
new cvActivity;             // amx_show_activity: 1 = kary bez nicku admina
new g_ActBase = -1;         // wartosc sprzed wlaczenia, -1 = nic nie zmienialismy

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	// 0 = standardowe amx_ban <gracz> <minuty> <powod>, 1 = AmxBans: <minuty> <gracz> <powod>
	cvBanFormat = register_cvar("klasyk_ban_format", "0");

	register_menucmd(register_menuid(MENU_NAME), 1023, "menu_Action");

	register_clcmd("amxmodmenu", "cmd_Menu");
	register_clcmd("amx_menu", "cmd_Menu");
	register_clcmd("say /am", "cmd_Menu");
	register_clcmd("say_team /am", "cmd_Menu");
	register_clcmd("klasyk_powod", "cmd_Reason");
	register_concmd("amx_ssban", "cmd_SSBan", ADMIN_BAN, "<minuty> <gracz> <powod> - zrzuty ekranu, potem ban");

	register_clcmd("say /cichy", "cmd_Silent");
	register_clcmd("say_team /cichy", "cmd_Silent");
	register_clcmd("amx_cichy", "cmd_Silent");
	// te dwie komendy zawsze pokazuja graczom nick admina
	register_clcmd("amx_say", "cmd_Naming");
	register_clcmd("amx_psay", "cmd_Naming");

	register_clcmd("say", "cmd_Say");
	register_clcmd("say_team", "cmd_SayTeam");

	register_event("HLTV", "ev_NewRound", "a", "1=0", "2=0");

	g_GagEnd = TrieCreate();
	g_MaxPlayers = get_maxplayers();

	cvActivity = register_cvar("amx_show_activity", "2");
	silent_load();
	set_task(2.0, "task_Activity", TASK_ACT, _, _, "b");
}

public plugin_natives()
{
	register_library("klasykcs_admin");
	register_native("klasyk_is_silent_admin", "native_is_silent");
}

public plugin_end()
{
	if (g_ActBase != -1) set_pcvar_num(cvActivity, g_ActBase);
	TrieDestroy(g_GagEnd);
	TrieDestroy(g_SilentKeys);
}

public client_authorized(id) silent_check(id);

public client_putinserver(id)
{
	reset_player(id);
	if (is_user_bot(id) || is_user_hltv(id)) return;

	silent_check(id);
	activity_update();
	if (g_Silent[id]) set_task(6.0, "task_SilentNote", id + TASK_ACT);

	// wyciszenie wraca po ponownym wejsciu
	new key[36], end;
	gag_key(id, key, charsmax(key));
	if (!TrieGetCell(g_GagEnd, key, end)) return;
	if (end && end <= get_systime()) TrieDeleteKey(g_GagEnd, key);
	else apply_gag(id, end);
}

public client_disconnected(id)
{
	remove_task(id + TASK_UNGAG);
	if (g_SSStep[id]) ss_fled(id);
	remove_task(id + TASK_ACT);
	g_Silent[id] = false;
	reset_player(id);
}

reset_player(id)
{
	g_Gagged[id] = false;
	g_Target[id] = 0;
	g_State[id] = S_MAIN;
	g_Page[id] = 0;
	g_MenuSS[id] = false;
	g_SSStep[id] = 0;
	remove_task(id + TASK_SS);
}

bool:can(id, flags) return bool:(get_user_flags(id) & flags);
bool:is_staff(id)   return can(id, ADMIN_MENU | ADMIN_KICK | ADMIN_BAN | ADMIN_BAN_TEMP | ADMIN_SLAY);

bool:is_protected(id, player)
	return player != id && can(player, ADMIN_IMMUNITY);

target_of(id)
{
	if (!g_Target[id]) return 0;
	new p = find_player("k", g_Target[id]);
	return (p && is_user_connected(p)) ? p : 0;
}

/* ---------------- Otwieranie ---------------- */

public cmd_Menu(id)
{
	// zwykly gracz: przepuszczamy do standardowego amx_menu
	if (!is_user_connected(id) || !is_staff(id)) return PLUGIN_CONTINUE;
	g_Page[id] = 0;
	show_state(id, S_MAIN);
	return PLUGIN_HANDLED;
}

pointed_player(id)
{
	new target;
	if (is_user_alive(id))
	{
		new body;
		get_user_aiming(id, target, body);
	}
	else target = pev(id, pev_iuser2);

	if (target < 1 || target > g_MaxPlayers || target == id || !is_user_connected(target)) return 0;
	return target;
}

/* ---------------- Rysowanie ---------------- */

add_item(body[], size, &len, &keys, key, bool:enabled, const text[])
{
	if (enabled)
	{
		len += formatex(body[len], size - len, "\r%d.\w %s^n", key, text);
		keys |= (1 << (key - 1));
	}
	else len += formatex(body[len], size - len, "\d%d. %s^n", key, text);
}

show_state(id, st)
{
	new body[512], size = charsmax(body), len, keys = MENU_KEY_0, item[96], name[32], p, i;

	// ekrany dotyczace konkretnego gracza
	if (st >= S_ACTION && st <= S_TEAM)
	{
		p = target_of(id);
		if (!p)
		{
			client_print_color(id, print_team_default, "%s Ten gracz już wyszedł z serwera.", TAG);
			st = S_PLAYERS;
		}
		else get_user_name(p, name, charsmax(name));
	}
	g_State[id] = st;

	switch (st)
	{
		case S_MAIN:
		{
			len = formatex(body, size, "\yMenu admina \wKlasykCS.pl^n^n");
			add_item(body, size, len, keys, 1, true, "Gracze");

			p = pointed_player(id);
			g_Target[id] = p ? get_user_userid(p) : 0;
			if (p)
			{
				get_user_name(p, name, charsmax(name));
				formatex(item, charsmax(item), "Na celowniku: \y%s", name);
			}
			else copy(item, charsmax(item), "Na celowniku: nikt");
			add_item(body, size, len, keys, 2, p && !is_protected(id, p), item);

			len += formatex(body[len], size - len, "^n");
			add_item(body, size, len, keys, 3, can(id, ADMIN_MAP), "Restart gry");
			add_item(body, size, len, keys, 4, can(id, ADMIN_LEVEL_A),
				g_Balance ? "Wyrównanie drużyn \y(od nowej rundy)" : "Wyrównaj drużyny od nowej rundy");
			add_item(body, size, len, keys, 5, true, "Więcej narzędzi");
			add_item(body, size, len, keys, 6, true, g_Silent[id] ? "Cichy admin: \ywłączony" : "Cichy admin: \dwyłączony");
			len += formatex(body[len], size - len, "^n\r0.\w Wyjdź");
		}
		case S_PLAYERS:
		{
			g_ListNum[id] = 0;
			for (i = 1; i <= g_MaxPlayers; i++)
				if (is_user_connected(i) && !is_user_hltv(i))
					g_List[id][g_ListNum[id]++] = get_user_userid(i);

			new pages = max(1, (g_ListNum[id] + PER_PAGE - 1) / PER_PAGE);
			g_Page[id] = clamp(g_Page[id], 0, pages - 1);

			len = formatex(body, size, "\yWybierz gracza \w%d/%d^n^n", g_Page[id] + 1, pages);
			new start = g_Page[id] * PER_PAGE;
			for (i = start; i < min(start + PER_PAGE, g_ListNum[id]); i++)
			{
				p = find_player("k", g_List[id][i]);
				get_user_name(p, name, charsmax(name));
				formatex(item, charsmax(item), "%s \d%s%s%s", name, team_tag(p),
					g_Gagged[p] ? " wyciszony" : "", can(p, ADMIN_KICK) ? " admin" : "");
				add_item(body, size, len, keys, i - start + 1, !is_protected(id, p), item);
			}
			len += formatex(body[len], size - len, "^n");
			if (g_Page[id] > 0) add_item(body, size, len, keys, 8, true, "Poprzednia strona");
			if (g_Page[id] < pages - 1) add_item(body, size, len, keys, 9, true, "Następna strona");
			len += formatex(body[len], size - len, "\r0.\w Wstecz");
		}
		case S_ACTION:
		{
			new auth[36], ping, loss;
			get_user_authid(p, auth, charsmax(auth));
			get_user_ping(p, ping, loss);
			len = formatex(body, size, "\y%s \d%s^n\w%s^nFragi %d, zgony %d, ping %d^n^n",
				name, team_tag(p), auth, get_user_frags(p), cs_get_user_deaths(p), ping);

			new bool:bot = bool:is_user_bot(p);
			new bool:alive = bool:is_user_alive(p);
			add_item(body, size, len, keys, 1, can(id, ADMIN_KICK), "Wyrzuć");
			add_item(body, size, len, keys, 2, !bot && can(id, ADMIN_BAN | ADMIN_BAN_TEMP), "Zbanuj");
			add_item(body, size, len, keys, 3, !bot && can(id, ADMIN_KICK), g_Gagged[p] ? "Zdejmij wyciszenie" : "Wycisz (czat i mikrofon)");
			add_item(body, size, len, keys, 4, alive && can(id, ADMIN_SLAY), "Uderz (slap)");
			add_item(body, size, len, keys, 5, alive && can(id, ADMIN_SLAY), "Zabij (slay)");
			add_item(body, size, len, keys, 6, can(id, ADMIN_LEVEL_A), "Zmień drużynę");
			add_item(body, size, len, keys, 7, !bot && !g_SSStep[p] && can(id, ADMIN_BAN), "SS + ban \y(zrzuty ekranu i ban)");
			len += formatex(body[len], size - len, "^n\r0.\w Wstecz");
		}
		case S_KICK, S_BANREASON:
		{
			if (st == S_KICK) len = formatex(body, size, "\yWyrzuć: \w%s^n\yPowód:^n^n", name);
			else len = formatex(body, size, "\y%s: \w%s \d(%s)^n\yPowód:^n^n", g_MenuSS[id] ? "SS + ban" : "Zbanuj", name, g_BanName[g_BanSel[id]]);
			for (i = 0; i < sizeof g_Reasons; i++)
				add_item(body, size, len, keys, i + 1, true, g_Reasons[i]);
			add_item(body, size, len, keys, 8, true, "Wpisz własny powód");
			len += formatex(body[len], size - len, "^n\r0.\w Wstecz");
		}
		case S_BANTIME:
		{
			len = formatex(body, size, "\y%s: \w%s^n\yNa jak długo:^n^n", g_MenuSS[id] ? "SS + ban" : "Zbanuj", name);
			for (i = 0; i < sizeof g_BanMin; i++)
				add_item(body, size, len, keys, i + 1, ban_time_ok(id, g_BanMin[i]), g_BanName[i]);
			len += formatex(body[len], size - len, "^n\r0.\w Wstecz");
		}
		case S_GAG:
		{
			len = formatex(body, size, "\yWycisz: \w%s^n\yNa jak długo:^n^n", name);
			for (i = 0; i < sizeof g_GagMin; i++)
				add_item(body, size, len, keys, i + 1, true, g_GagName[i]);
			len += formatex(body[len], size - len, "^n\r0.\w Wstecz");
		}
		case S_SLAP:
		{
			len = formatex(body, size, "\yUderz: \w%s \d(%d HP)^n^n", name, get_user_health(p));
			for (i = 0; i < sizeof g_SlapDmg; i++)
			{
				formatex(item, charsmax(item), "%d obrażeń", g_SlapDmg[i]);
				add_item(body, size, len, keys, i + 1, bool:is_user_alive(p), item);
			}
			len += formatex(body[len], size - len, "^n\r0.\w Wstecz");
		}
		case S_TEAM:
		{
			new CsTeams:t = cs_get_user_team(p);
			len = formatex(body, size, "\yZmień drużynę: \w%s^n^n", name);
			add_item(body, size, len, keys, 1, t == CS_TEAM_CT, "Do terrorystów");
			add_item(body, size, len, keys, 2, t == CS_TEAM_T, "Do antyterrorystów");
			add_item(body, size, len, keys, 3, t == CS_TEAM_T || t == CS_TEAM_CT, "Na widownię");
			if (t != CS_TEAM_T && t != CS_TEAM_CT)
				len += formatex(body[len], size - len, "^n\dGracz musi sam wejść do gry z widowni.^n");
			len += formatex(body[len], size - len, "^n\r0.\w Wstecz");
		}
		case S_TOOLS:
		{
			len = formatex(body, size, "\yWięcej narzędzi^n^n");
			for (i = 0; i < sizeof g_ToolCmd; i++)
				add_item(body, size, len, keys, i + 1, can(id, g_ToolFlag[i]), g_ToolName[i]);
			len += formatex(body[len], size - len, "^n\r0.\w Wstecz");
		}
		case S_RESTART:
		{
			len = formatex(body, size, "\yRestart gry^n\wWyzeruje wynik meczu i fragi wszystkich.^n^n");
			add_item(body, size, len, keys, 1, true, "Tak, restartuj");
			len += formatex(body[len], size - len, "^n\r0.\w Wstecz");
		}
	}
	show_menu(id, keys, body, -1, MENU_NAME);
}

team_tag(p)
{
	new tag[8];
	switch (cs_get_user_team(p))
	{
		case CS_TEAM_T:  tag = "TT";
		case CS_TEAM_CT: tag = "CT";
		default:         tag = "SPEC";
	}
	return tag;
}

bool:ban_time_ok(id, minutes)
{
	if (can(id, ADMIN_BAN | ADMIN_RCON)) return true;
	new maxTime = get_cvar_num("amx_tempban_maxtime");
	return can(id, ADMIN_BAN_TEMP) && minutes > 0 && minutes <= maxTime;
}

/* ---------------- Wybor w menu ---------------- */

public menu_Action(id, key)
{
	if (!is_user_connected(id) || !is_staff(id)) return PLUGIN_HANDLED;

	new st = g_State[id];
	new n = key + 1;  // klawisz 0 daje 10

	if (n == 10)
	{
		switch (st)
		{
			case S_MAIN: return PLUGIN_HANDLED;
			case S_PLAYERS, S_TOOLS, S_RESTART: show_state(id, S_MAIN);
			case S_ACTION: show_state(id, S_PLAYERS);
			case S_BANREASON: show_state(id, S_BANTIME);
			default: show_state(id, S_ACTION);
		}
		return PLUGIN_HANDLED;
	}

	new p;
	if (st >= S_ACTION && st <= S_TEAM)
	{
		p = target_of(id);
		if (!p || is_protected(id, p))
		{
			show_state(id, S_PLAYERS);
			return PLUGIN_HANDLED;
		}
	}

	switch (st)
	{
		case S_MAIN: switch (n)
		{
			case 1: { g_Page[id] = 0; show_state(id, S_PLAYERS); }
			case 2: show_state(id, S_ACTION);
			case 3: if (can(id, ADMIN_MAP)) show_state(id, S_RESTART);
			case 4: if (can(id, ADMIN_LEVEL_A))
			{
				g_Balance = !g_Balance;
				if (g_Balance) announce(id, "wyrówna drużyny od nowej rundy");
				show_state(id, S_MAIN);
			}
			case 5: show_state(id, S_TOOLS);
			case 6: { silent_toggle(id); show_state(id, S_MAIN); }
		}
		case S_PLAYERS:
		{
			if (n == 8) { g_Page[id]--; show_state(id, S_PLAYERS); }
			else if (n == 9) { g_Page[id]++; show_state(id, S_PLAYERS); }
			else
			{
				new idx = g_Page[id] * PER_PAGE + key;
				if (idx >= g_ListNum[id]) return PLUGIN_HANDLED;
				g_Target[id] = g_List[id][idx];
				p = target_of(id);
				show_state(id, (p && is_protected(id, p)) ? S_PLAYERS : S_ACTION);
			}
		}
		case S_ACTION: switch (n)
		{
			case 1: show_state(id, S_KICK);
			case 2: { g_MenuSS[id] = false; show_state(id, S_BANTIME); }
			case 3:
			{
				if (!g_Gagged[p]) show_state(id, S_GAG);
				else if (can(id, ADMIN_KICK))
				{
					ungag(p);
					log_action(id, p, "ungag");
					announce_on(id, "zdejmuje wyciszenie:", p);
					show_state(id, S_ACTION);
				}
			}
			case 4: show_state(id, S_SLAP);
			case 5:
			{
				if (can(id, ADMIN_SLAY) && is_user_alive(p))
				{
					user_kill(p);
					log_action(id, p, "slay");
					announce_on(id, "zabija:", p);
				}
				show_state(id, S_ACTION);
			}
			case 6: show_state(id, S_TEAM);
			case 7: if (can(id, ADMIN_BAN)) { g_MenuSS[id] = true; show_state(id, S_BANTIME); }
		}
		case S_KICK, S_BANREASON:
		{
			if (n == 8)
			{
				g_WriteBan[id] = (st == S_BANREASON);
				client_print_color(id, print_team_default, "%s Wpisz powód i naciśnij Enter.", TAG);
				client_cmd(id, "messagemode klasyk_powod");
			}
			else if (n <= sizeof g_Reasons) punish(id, st == S_BANREASON, g_Reasons[n - 1]);
		}
		case S_BANTIME:
		{
			if (n > sizeof g_BanMin || !ban_time_ok(id, g_BanMin[n - 1])) return PLUGIN_HANDLED;
			g_BanSel[id] = n - 1;
			show_state(id, S_BANREASON);
		}
		case S_GAG:
		{
			if (n > sizeof g_GagMin || !can(id, ADMIN_KICK)) return PLUGIN_HANDLED;
			gag(p, g_GagMin[n - 1]);
			log_action(id, p, "gag");
			new txt[64];
			formatex(txt, charsmax(txt), "wycisza (%s):", g_GagName[n - 1]);
			announce_on(id, txt, p);
			show_state(id, S_ACTION);
		}
		case S_SLAP:
		{
			if (n > sizeof g_SlapDmg || !can(id, ADMIN_SLAY)) return PLUGIN_HANDLED;
			if (is_user_alive(p))
			{
				user_slap(p, g_SlapDmg[n - 1]);
				log_action(id, p, "slap");
			}
			show_state(id, is_user_alive(p) ? S_SLAP : S_ACTION);
		}
		case S_TEAM:
		{
			if (!can(id, ADMIN_LEVEL_A)) return PLUGIN_HANDLED;
			new CsTeams:t = n == 1 ? CS_TEAM_T : (n == 2 ? CS_TEAM_CT : CS_TEAM_SPECTATOR);
			new CsTeams:now = cs_get_user_team(p);
			if (now != t && (now == CS_TEAM_T || now == CS_TEAM_CT))
			{
				move_player(p, t);
				log_action(id, p, "team");
				announce_on(id, t == CS_TEAM_T ? "przenosi do TT:" : (t == CS_TEAM_CT ? "przenosi do CT:" : "przenosi na widownię:"), p);
			}
			show_state(id, S_ACTION);
		}
		case S_TOOLS:
		{
			if (n <= sizeof g_ToolCmd) client_cmd(id, "%s", g_ToolCmd[n - 1]);
		}
		case S_RESTART:
		{
			if (n == 1 && can(id, ADMIN_MAP))
			{
				announce(id, "restartuje grę");
				server_cmd("sv_restart 1");
			}
		}
	}
	return PLUGIN_HANDLED;
}

public cmd_Reason(id)
{
	if (!is_user_connected(id) || !is_staff(id)) return PLUGIN_HANDLED;
	if (g_State[id] != S_KICK && g_State[id] != S_BANREASON) return PLUGIN_HANDLED;

	new reason[32];
	read_args(reason, charsmax(reason));
	remove_quotes(reason);
	clean_reason(reason);

	if (!reason[0]) show_state(id, g_State[id]);
	else punish(id, bool:g_WriteBan[id], reason);
	return PLUGIN_HANDLED;
}

// znaki, ktore moglyby rozbic komende serwera
clean_reason(reason[])
{
	for (new i = 0; reason[i]; i++)
		if (reason[i] == '"' || reason[i] == ';' || reason[i] == '%' || (reason[i] > 0 && reason[i] < 32)) reason[i] = ' ';
	trim(reason);
}

// Kick i ban ida przez amx_kick / amx_ban, dzieki czemu uprawnienia, logi
// i (pozniej) AmxBans dzialaja tak samo jak przy komendach z konsoli.
punish(id, bool:ban, const reason[])
{
	new p = target_of(id);
	if (!p)
	{
		show_state(id, S_PLAYERS);
		return;
	}
	if (!ban)
		client_cmd(id, "amx_kick ^"#%d^" ^"%s^"", get_user_userid(p), reason);
	else if (g_MenuSS[id])
		ss_start(id, p, g_BanMin[g_BanSel[id]], reason);
	else
		do_ban(id, p, g_BanMin[g_BanSel[id]], reason);
}

// admin = 0: ban nadaje serwer
do_ban(admin, p, minutes, const reason[])
{
	new cmd[160], uid = get_user_userid(p);
	if (get_pcvar_num(cvBanFormat))
		formatex(cmd, charsmax(cmd), "amx_ban ^"%d^" ^"#%d^" ^"%s^"", minutes, uid, reason);
	else
		formatex(cmd, charsmax(cmd), "amx_ban ^"#%d^" ^"%d^" ^"%s^"", uid, minutes, reason);
	if (admin) client_cmd(admin, "%s", cmd);
	else server_cmd("%s", cmd);
}

/* ---------------- SS + ban ---------------- */

// Zrzuty zapisuja sie na komputerze gracza (folder cstrike), jak w kazdym SS-banie.
public cmd_SSBan(id, level, cid)
{
	if (!cmd_access(id, level, cid, 4)) return PLUGIN_HANDLED;

	new a1[32], a2[32], reason[64];
	read_argv(1, a1, charsmax(a1));
	read_argv(2, a2, charsmax(a2));
	read_argv(3, reason, charsmax(reason));
	clean_reason(reason);

	// kolejnosc jak w AmxBans (minuty, gracz), ale przyjmujemy tez odwrotna
	new bool:minFirst = bool:is_str_num(a1);
	if (!minFirst && !is_str_num(a2))
	{
		console_print(id, "Uzycie: amx_ssban <minuty> <gracz> <powod>");
		return PLUGIN_HANDLED;
	}
	new minutes = str_to_num(minFirst ? a1 : a2);
	new p = cmd_target(id, minFirst ? a2 : a1, CMDTARGET_OBEY_IMMUNITY | CMDTARGET_NO_BOTS);
	if (!p) return PLUGIN_HANDLED;
	if (id && !ban_time_ok(id, minutes)) return PLUGIN_HANDLED;
	ss_start(id, p, minutes, reason);
	return PLUGIN_HANDLED;
}

ss_start(admin, p, minutes, const reason[])
{
	if (g_SSStep[p]) return;
	g_SSStep[p] = 1;
	g_SSAdmin[p] = admin ? get_user_userid(admin) : 0;
	g_SSMin[p] = minutes;
	copy(g_SSReason[p], charsmax(g_SSReason[]), reason);

	new name[32], auth[36], adm[32], when[32];
	get_user_name(p, name, charsmax(name));
	get_user_authid(p, auth, charsmax(auth));
	if (admin && !g_Silent[admin]) get_user_name(admin, adm, charsmax(adm));
	else copy(adm, charsmax(adm), "Serwer");
	get_time("%d.%m.%Y %H:%M:%S", when, charsmax(when));

	// podpis widoczny na zrzutach; zamykamy tez otwarte menu gracza
	show_menu(p, 0, "^n", 1);
	set_hudmessage(255, 60, 60, 0.02, 0.22, 0, 0.0, SS_COUNT * SS_DELAY + 1.5, 0.0, 0.0, 4);
	show_hudmessage(p, "KlasykCS.pl - SS + BAN^nGracz: %s^nSteamID: %s^nAdmin: %s^nPowod: %s^nData: %s", name, auth, adm, reason, when);

	client_print_color(p, print_team_default, "%s Robimy zrzuty ekranu. Znajdziesz je w folderze ^4cstrike^1 swojej gry.", TAG);
	if (admin)
	{
		log_action(admin, p, "ssban");
		announce_on(admin, "robi SS i banuje:", p);
	}
	set_task(0.5, "task_SS", p + TASK_SS);
}

public task_SS(taskid)
{
	new p = taskid - TASK_SS;
	if (!is_user_connected(p) || !g_SSStep[p]) return;

	if (g_SSStep[p] <= SS_COUNT)
	{
		client_cmd(p, "snapshot");
		g_SSStep[p]++;
		set_task(SS_DELAY, "task_SS", taskid);
		return;
	}
	g_SSStep[p] = 0;
	do_ban(ss_admin(p), p, g_SSMin[p], g_SSReason[p]);
}

ss_admin(p)
{
	if (!g_SSAdmin[p]) return 0;
	new a = find_player("k", g_SSAdmin[p]);
	return (a && is_user_connected(a)) ? a : 0;
}

// gracz uciekl w trakcie SS: admin dostaje liste rozlaczonych z AmxBans
ss_fled(p)
{
	new a = ss_admin(p), name[32];
	if (!a || a == p) return;
	get_user_name(p, name, charsmax(name));
	client_print_color(a, print_team_default, "%s ^4%s^1 wyszedł przed banem. Wybierz go z listy rozłączonych.", TAG, name);
	if (get_pcvar_num(cvBanFormat)) set_task(1.0, "task_Fled", g_SSAdmin[p] + TASK_FLED);
}

public task_Fled(taskid)
{
	new a = find_player("k", taskid - TASK_FLED);
	if (a && is_user_connected(a)) client_cmd(a, "amx_bandisconnectedmenu");
}

/* ---------------- Komunikaty i logi ---------------- */

announce(id, const what[])
{
	new txt[128];
	formatex(txt, charsmax(txt), "%s.", what);
	tell_all(id, txt);
}

// nick cichego admina widza tylko inni admini
tell_all(id, const what[])
{
	new name[32];
	get_user_name(id, name, charsmax(name));
	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (!is_user_connected(i) || is_user_bot(i)) continue;
		if (!g_Silent[id]) client_print_color(i, print_team_default, "%s Admin ^4%s^1 %s", TAG, name, what);
		else if (is_staff(i)) client_print_color(i, print_team_default, "%s Admin ^4%s^1 (cichy) %s", TAG, name, what);
		else client_print_color(i, print_team_default, "%s Admin %s", TAG, what);
	}
}

announce_on(id, const what[], player)
{
	// np. cichy admin przenosi sam siebie na widownie
	if (g_Silent[id] && id == player) return;

	new name2[32], txt[128];
	get_user_name(player, name2, charsmax(name2));
	formatex(txt, charsmax(txt), "%s ^4%s^1.", what, name2);
	tell_all(id, txt);
}

log_action(id, player, const what[])
{
	new name[32], auth[36], name2[32], auth2[36];
	get_user_name(id, name, charsmax(name));
	get_user_authid(id, auth, charsmax(auth));
	get_user_name(player, name2, charsmax(name2));
	get_user_authid(player, auth2, charsmax(auth2));
	log_amx("Menu: ^"%s<%s>^" %s ^"%s<%s>^"", name, auth, what, name2, auth2);
}

/* ---------------- Cichy admin ---------------- */

public bool:native_is_silent(plugin, params)
{
	new id = get_param(1);
	return id >= 1 && id <= 32 && g_Silent[id] && is_user_connected(id) && is_staff(id);
}

public cmd_Silent(id)
{
	if (!is_user_connected(id) || !is_staff(id)) return PLUGIN_CONTINUE;
	silent_toggle(id);
	return PLUGIN_HANDLED;
}

public cmd_Naming(id)
{
	if (!is_user_connected(id) || !is_staff(id) || !g_Silent[id]) return PLUGIN_CONTINUE;
	console_print(id, "[KlasykCS] Cichy admin: ta komenda pokazalaby Twoj nick. Wylacz tryb komenda /cichy.");
	client_print_color(id, print_team_default, "%s Nie wysłano: ta komenda pokazałaby Twój nick. Najpierw wyłącz ^4/cichy^1.", TAG);
	return PLUGIN_HANDLED;
}

silent_toggle(id)
{
	new key[36];
	g_Silent[id] = !g_Silent[id];
	if (silent_key(id, key, charsmax(key)))
	{
		if (g_Silent[id]) TrieSetCell(g_SilentKeys, key, 1);
		else TrieDeleteKey(g_SilentKeys, key);
		silent_save();
	}
	activity_update();
	log_action(id, id, g_Silent[id] ? "cichy wlaczony" : "cichy wylaczony");
	client_print_color(id, print_team_default, g_Silent[id]
		? "%s Cichy admin ^4włączony^1. Gracze nie widzą, że jesteś adminem. Tryb zostaje po zmianie mapy."
		: "%s Cichy admin ^4wyłączony^1. Gracze znowu widzą, że jesteś adminem.", TAG);
}

public task_SilentNote(taskid)
{
	new id = taskid - TASK_ACT;
	if (is_user_connected(id) && is_staff(id))
		client_print_color(id, print_team_default, "%s Cichy admin jest ^4włączony^1. Wyłączysz go komendą ^4/cichy^1.", TAG);
}

// tylko prawdziwy SteamID, zeby trybu nie dostal ktos inny
bool:silent_key(id, key[], len)
{
	get_user_authid(id, key, len);
	return equal(key, "STEAM_", 6) && isdigit(key[6]);
}

silent_check(id)
{
	new key[36];
	if (silent_key(id, key, charsmax(key)) && TrieKeyExists(g_SilentKeys, key)) g_Silent[id] = true;
}

// Kary z amx_kick, amx_ban i AmxBans sa bez nicku, dopoki gra cichy admin.
activity_update()
{
	new bool:on;
	for (new i = 1; i <= g_MaxPlayers && !on; i++)
		on = g_Silent[i] && is_user_connected(i) && is_staff(i);

	if (on)
	{
		if (g_ActBase == -1) g_ActBase = get_pcvar_num(cvActivity);
		if (g_ActBase == 2 || g_ActBase == 3) set_pcvar_num(cvActivity, 1);
		else if (g_ActBase == 4) set_pcvar_num(cvActivity, 5);
	}
	else if (g_ActBase != -1)
	{
		set_pcvar_num(cvActivity, g_ActBase);
		g_ActBase = -1;
	}
}

// AmxBans oglasza bana dopiero po odpowiedzi bazy, wiec przy wyjsciu
// admina nie przywracamy nicku od razu, tylko w tym zadaniu
public task_Activity() 
{
	static quiet;
	for (new i = 1; i <= g_MaxPlayers; i++)
		if (g_Silent[i] && is_user_connected(i)) { quiet = 0; activity_update(); return; }
	if (g_ActBase != -1 && ++quiet >= 8) { quiet = 0; activity_update(); }
}

silent_load()
{
	g_SilentKeys = TrieCreate();
	get_datadir(g_SilentFile, charsmax(g_SilentFile));
	add(g_SilentFile, charsmax(g_SilentFile), "/klasykcs_cichy.txt");

	new f = fopen(g_SilentFile, "rt"), line[40];
	if (!f) return;
	while (fgets(f, line, charsmax(line)))
	{
		trim(line);
		if (line[0]) TrieSetCell(g_SilentKeys, line, 1);
	}
	fclose(f);
}

silent_save()
{
	new f = fopen(g_SilentFile, "wt"), key[36];
	if (!f)
	{
		log_amx("Nie mozna zapisac %s", g_SilentFile);
		return;
	}
	new TrieIter:it = TrieIterCreate(g_SilentKeys);
	for (; !TrieIterEnded(it); TrieIterNext(it))
	{
		TrieIterGetKey(it, key, charsmax(key));
		fprintf(f, "%s^n", key);
	}
	TrieIterDestroy(it);
	fclose(f);
}

/* ---------------- Wyciszanie ---------------- */

gag_key(id, key[], len)
{
	get_user_authid(id, key, len);
	// bez wlasnego SteamID rozpoznajemy po IP
	if (!equal(key, "STEAM_", 6) && !equal(key, "VALVE_", 6) || equal(key, "STEAM_ID_", 9) || equal(key, "VALVE_ID_", 9))
		get_user_ip(id, key, len, 1);
}

gag(p, minutes)
{
	new key[36], end = minutes ? get_systime() + minutes * 60 : 0;
	gag_key(p, key, charsmax(key));
	TrieSetCell(g_GagEnd, key, end);
	apply_gag(p, end);
}

apply_gag(p, end)
{
	g_Gagged[p] = true;
	set_speak(p, SPEAK_MUTED);
	remove_task(p + TASK_UNGAG);
	if (end) set_task(float(max(1, end - get_systime())), "task_Ungag", p + TASK_UNGAG);
}

ungag(p)
{
	new key[36];
	gag_key(p, key, charsmax(key));
	TrieDeleteKey(g_GagEnd, key);
	remove_task(p + TASK_UNGAG);
	g_Gagged[p] = false;
	set_speak(p, SPEAK_NORMAL);
}

public task_Ungag(taskid)
{
	new p = taskid - TASK_UNGAG;
	if (!is_user_connected(p)) return;
	ungag(p);
	client_print_color(p, print_team_default, "%s Twoje wyciszenie minęło. Możesz znowu pisać i mówić.", TAG);
}

public cmd_Say(id)     return check_gag(id, false);
public cmd_SayTeam(id) return check_gag(id, true);

check_gag(id, bool:team)
{
	if (!is_user_connected(id) || !g_Gagged[id]) return PLUGIN_CONTINUE;

	new msg[64];
	read_args(msg, charsmax(msg));
	remove_quotes(msg);
	trim(msg);
	// komendy serwera i zgloszenia do adminow (say_team @tekst) dzialaja dalej
	if (msg[0] == '/' && contain(msg, " ") == -1) return PLUGIN_CONTINUE;
	if (team && msg[0] == '@') return PLUGIN_CONTINUE;

	client_print_color(id, print_team_default, "%s Jesteś wyciszony przez admina.", TAG);
	return PLUGIN_HANDLED;
}

/* ---------------- Druzyny ---------------- */

move_player(p, CsTeams:team)
{
	if (is_user_alive(p))
	{
		new deaths = cs_get_user_deaths(p);
		user_silentkill(p, 1);
		cs_set_user_deaths(p, deaths);
	}
	cs_set_user_team(p, team);
	cs_reset_user_model(p);
}

public ev_NewRound()
{
	if (!g_Balance) return;
	g_Balance = false;

	new t[32], ct[32], nt, nct;
	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (!is_user_connected(i)) continue;
		switch (cs_get_user_team(i))
		{
			case CS_TEAM_T:  t[nt++] = i;
			case CS_TEAM_CT: ct[nct++] = i;
		}
	}

	new moved, name[32], p, k;
	while (abs(nt - nct) > 1)
	{
		if (nt > nct) { k = random(nt);  p = t[k];  t[k]  = t[--nt];  ct[nct++] = p; cs_set_user_team(p, CS_TEAM_CT); }
		else          { k = random(nct); p = ct[k]; ct[k] = ct[--nct]; t[nt++]  = p; cs_set_user_team(p, CS_TEAM_T); }
		cs_reset_user_model(p);
		get_user_name(p, name, charsmax(name));
		client_print_color(0, print_team_default, "%s Wyrównanie drużyn: ^4%s^1 przechodzi do %s.", TAG, name, cs_get_user_team(p) == CS_TEAM_T ? "TT" : "CT");
		moved++;
	}
	if (!moved) client_print_color(0, print_team_default, "%s Drużyny są już równe.", TAG);
}
