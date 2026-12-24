/*
 * KlasykCS.pl - Rangi, statystyki, MVP, HUD i prefiksy czatu
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 * Wymaga: AMX Mod X 1.10, moduly: cstrike, csx, fun, nvault
 */

#include <amxmodx>
#include <amxmisc>
#include <cstrike>
#include <csx>
#include <fun>
#include <nvault>
#include <engine>

#define PLUGIN  "KlasykCS Rangi"
#define VERSION "1.3"
#define AUTHOR  "AK-DeVLab"

#define TASK_HUD   1000
#define TOP_SIZE   15
#define TAG        "^4[KlasykCS]^1"

// tytul strefy z pluginu klasykcs_dd2 (opcjonalny - bez niego czat dziala jak dawniej)
native klasyk_get_zone_title(id, output[], len);
// tag ekipy z pluginu klasykcs_ekipy (tez opcjonalny)
native klasyk_get_crew_tag(id, output[], len);

new const g_RankNames[][] = {
	"Szeregowy", "St. Szeregowy", "Kapral", "St. Kapral", "Plutonowy",
	"Sierżant", "St. Sierżant", "Mł. Chorąży", "Chorąży", "St. Chorąży",
	"Podporucznik", "Porucznik", "Kapitan", "Major", "Podpułkownik",
	"Pułkownik", "Generał"
};

new const g_RankPoints[] = {
	0, 50, 120, 220, 350,
	520, 730, 1000, 1350, 1800,
	2400, 3100, 4000, 5200, 6700,
	8500, 11000
};

// statystyki gracza
new g_Points[33], g_Kills[33], g_Deaths[33], g_HS[33], g_MVP[33], g_Time[33];
new g_Rank[33];
new bool:g_Loaded[33], bool:g_HudOn[33];
new g_Key[33][64];
new g_JoinTime[33];

// runda
new g_RoundKills[33], g_RoundDmg[33];
new g_BombPlanter, g_BombDefuser, bool:g_BombExploded;

// top
new g_TopName[TOP_SIZE][32], g_TopKey[TOP_SIZE][64], g_TopPoints[TOP_SIZE], g_TopKills[TOP_SIZE], g_TopDeaths[TOP_SIZE], g_TopHS[TOP_SIZE];
new g_TopCount;

new g_Vault, g_HudSync;
new g_MaxPlayers;

new cvMinPlayers, cvPktKill, cvPktHS, cvPktPlant, cvPktDefuse, cvPktExplode, cvPktWin, cvPktMVP, cvPktDeath;
new cvHudSite, cvChatPrefix;

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvMinPlayers = register_cvar("klasyk_min_players", "4");
	cvPktKill    = register_cvar("klasyk_pkt_kill", "2");
	cvPktHS      = register_cvar("klasyk_pkt_hs", "1");
	cvPktPlant   = register_cvar("klasyk_pkt_plant", "2");
	cvPktDefuse  = register_cvar("klasyk_pkt_defuse", "3");
	cvPktExplode = register_cvar("klasyk_pkt_explode", "2");
	cvPktWin     = register_cvar("klasyk_pkt_win", "1");
	cvPktMVP     = register_cvar("klasyk_pkt_mvp", "3");
	cvPktDeath   = register_cvar("klasyk_pkt_death", "1");
	cvHudSite    = register_cvar("klasyk_hud_site", "KlasykCS.pl");
	cvChatPrefix = register_cvar("klasyk_chat_prefix", "1");

	register_event("DeathMsg", "ev_DeathMsg", "a");
	register_logevent("ev_RoundStart", 2, "1=Round_Start");
	register_logevent("ev_RoundEnd", 2, "1=Round_End");
	register_event("SendAudio", "ev_TerWin", "a", "2&%!MRAD_terwin");
	register_event("SendAudio", "ev_CtWin", "a", "2&%!MRAD_ctwin");

	register_clcmd("say", "cmd_Say");
	register_clcmd("say_team", "cmd_SayTeam");

	register_clcmd("say /rank", "cmd_Rank");
	register_clcmd("say /ranga", "cmd_Rank");
	register_clcmd("say /top15", "cmd_Top");
	register_clcmd("say /top", "cmd_Top");
	register_clcmd("say /rangi", "cmd_Ranks");
	register_clcmd("say /staty", "cmd_Stats");
	register_clcmd("say /stats", "cmd_Stats");
	register_clcmd("say /rs", "cmd_ResetScore");
	register_clcmd("say /resetscore", "cmd_ResetScore");
	register_clcmd("say /hud", "cmd_Hud");

	g_HudSync = CreateHudSyncObj();
	g_MaxPlayers = get_maxplayers();
}

public plugin_cfg()
{
	g_Vault = nvault_open("klasykcs_rangi");
	if (g_Vault == INVALID_HANDLE)
		set_fail_state("Nie mozna otworzyc nvault klasykcs_rangi");

	load_top();
}

public plugin_end()
{
	for (new id = 1; id <= g_MaxPlayers; id++)
		if (g_Loaded[id]) save_player(id);

	save_top();
	nvault_close(g_Vault);
}

public plugin_natives()
{
	register_library("klasykcs_rangi");
	register_native("klasyk_get_rank_name", "native_get_rank_name");
	register_native("klasyk_get_points", "native_get_points");
	set_native_filter("native_filter");
}

public native_filter(const name[], index, trap)
{
	if (!trap && (equal(name, "klasyk_get_zone_title") || equal(name, "klasyk_get_crew_tag") || equal(name, "klasyk_is_silent_admin"))) return PLUGIN_HANDLED;
	return PLUGIN_CONTINUE;
}

// klasyk_get_rank_name(id, output[], len)
public native_get_rank_name(plugin, params)
{
	new id = get_param(1);
	if (id < 1 || id > 32) return 0;
	set_string(2, g_RankNames[g_Rank[id]], get_param(3));
	return 1;
}

public native_get_points(plugin, params)
{
	new id = get_param(1);
	if (id < 1 || id > 32) return 0;
	return g_Points[id];
}

/* ---------------- Polaczenie / zapis ---------------- */

public client_authorized(id)
{
	reset_player(id);
	if (is_user_bot(id) || is_user_hltv(id)) return;

	build_key(id);
	load_player(id);
}

public client_putinserver(id)
{
	g_JoinTime[id] = get_systime();
	g_HudOn[id] = true;
	if (!is_user_bot(id) && !is_user_hltv(id))
		set_task(1.0, "task_Hud", id + TASK_HUD, _, _, "b");
}

public client_disconnected(id)
{
	remove_task(id + TASK_HUD);
	if (g_Loaded[id])
	{
		save_player(id);
		update_top(id);
	}
	reset_player(id);
}

public client_infochanged(id)
{
	if (!is_user_connected(id) || !g_Loaded[id]) return;

	// gracze bez SteamID sa zapisywani po nicku - zmiana nicku = inne konto
	if (equal(g_Key[id], "#", 1))
	{
		new newName[32], oldName[32];
		get_user_info(id, "name", newName, charsmax(newName));
		get_user_name(id, oldName, charsmax(oldName));
		if (!equal(newName, oldName))
		{
			save_player(id);
			update_top(id);
			formatex(g_Key[id], charsmax(g_Key[]), "#%s", newName);
			load_player(id);
		}
	}
}

reset_player(id)
{
	g_Points[id] = g_Kills[id] = g_Deaths[id] = g_HS[id] = g_MVP[id] = g_Time[id] = 0;
	g_Rank[id] = 0;
	g_Loaded[id] = false;
	g_Key[id][0] = 0;
	g_RoundKills[id] = g_RoundDmg[id] = 0;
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
	new data[128], ts;
	if (nvault_lookup(g_Vault, g_Key[id], data, charsmax(data), ts))
	{
		new p[6][12];
		parse(data, p[0], 11, p[1], 11, p[2], 11, p[3], 11, p[4], 11, p[5], 11);
		g_Points[id] = str_to_num(p[0]);
		g_Kills[id]  = str_to_num(p[1]);
		g_Deaths[id] = str_to_num(p[2]);
		g_HS[id]     = str_to_num(p[3]);
		g_MVP[id]    = str_to_num(p[4]);
		g_Time[id]   = str_to_num(p[5]);
	}
	g_Rank[id] = calc_rank(g_Points[id]);
	g_Loaded[id] = true;
}

save_player(id)
{
	if (!g_Loaded[id] || !g_Key[id][0]) return;

	new now = get_systime();
	if (g_JoinTime[id])
	{
		g_Time[id] += now - g_JoinTime[id];
		g_JoinTime[id] = now;
	}

	new data[128];
	formatex(data, charsmax(data), "%d %d %d %d %d %d", g_Points[id], g_Kills[id], g_Deaths[id], g_HS[id], g_MVP[id], g_Time[id]);
	nvault_set(g_Vault, g_Key[id], data);
}

calc_rank(points)
{
	new r = 0;
	for (new i = 0; i < sizeof g_RankPoints; i++)
		if (points >= g_RankPoints[i]) r = i;
	return r;
}

/* ---------------- Punkty ---------------- */

bool:enough_players()
	return count_humans() >= get_pcvar_num(cvMinPlayers);

// ludzie w druzynach, bez botow i widzow
count_humans()
{
	new n = 0;
	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (!is_user_connected(i) || is_user_bot(i) || is_user_hltv(i)) continue;
		new CsTeams:t = cs_get_user_team(i);
		if (t == CS_TEAM_T || t == CS_TEAM_CT) n++;
	}
	return n;
}

add_points(id, amount)
{
	if (!g_Loaded[id] || amount == 0) return;

	g_Points[id] += amount;
	if (g_Points[id] < 0) g_Points[id] = 0;

	new old = g_Rank[id];
	g_Rank[id] = calc_rank(g_Points[id]);

	if (g_Rank[id] > old)
	{
		new name[32];
		get_user_name(id, name, charsmax(name));
		client_print_color(0, id, "%s Gracz ^3%s^1 awansował na stopień ^4%s^1!", TAG, name, g_RankNames[g_Rank[id]]);
		client_cmd(id, "spk ^"events/task_complete^"");
	}
	else if (g_Rank[id] < old)
	{
		client_print_color(id, print_team_red, "%s Spadłeś do stopnia ^3%s^1.", TAG, g_RankNames[g_Rank[id]]);
	}
}

public ev_DeathMsg()
{
	new killer = read_data(1);
	new victim = read_data(2);
	new hs = read_data(3);

	if (victim < 1 || victim > g_MaxPlayers) return;

	new bool:counts = enough_players();

	if (g_Loaded[victim] && counts)
	{
		g_Deaths[victim]++;
		add_points(victim, -get_pcvar_num(cvPktDeath));
	}

	if (killer < 1 || killer > g_MaxPlayers || killer == victim) return;
	if (!is_user_connected(killer)) return;
	if (cs_get_user_team(killer) == cs_get_user_team(victim)) return;

	g_RoundKills[killer]++;

	if (!g_Loaded[killer] || !counts) return;

	g_Kills[killer]++;
	new pts = get_pcvar_num(cvPktKill);
	if (hs)
	{
		g_HS[killer]++;
		pts += get_pcvar_num(cvPktHS);
	}
	add_points(killer, pts);
}

public client_damage(attacker, victim, damage, wpnindex, hitplace, TA)
{
	if (TA || attacker < 1 || attacker > g_MaxPlayers || attacker == victim) return;
	g_RoundDmg[attacker] += damage;
}

public bomb_planted(planter)
{
	g_BombPlanter = planter;
	if (enough_players()) add_points(planter, get_pcvar_num(cvPktPlant));
}

public bomb_defused(defuser)
{
	g_BombDefuser = defuser;
	if (enough_players()) add_points(defuser, get_pcvar_num(cvPktDefuse));
}

public bomb_explode(planter, defuser)
{
	g_BombExploded = true;
	if (planter >= 1 && planter <= g_MaxPlayers && is_user_connected(planter) && enough_players())
		add_points(planter, get_pcvar_num(cvPktExplode));
}

public ev_TerWin() team_win(CS_TEAM_T);
public ev_CtWin()  team_win(CS_TEAM_CT);

team_win(CsTeams:team)
{
	if (!enough_players()) return;
	new pts = get_pcvar_num(cvPktWin);
	for (new i = 1; i <= g_MaxPlayers; i++)
		if (is_user_connected(i) && cs_get_user_team(i) == team)
			add_points(i, pts);
}

public ev_RoundStart()
{
	for (new i = 1; i <= g_MaxPlayers; i++)
		g_RoundKills[i] = g_RoundDmg[i] = 0;

	g_BombPlanter = g_BombDefuser = 0;
	g_BombExploded = false;

	save_all();
}

// restart z panelu nie wywoluje plugin_end, a nvault trafia na dysk dopiero przy zamknieciu
save_all()
{
	new bool:any = false;
	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (!is_user_connected(i) || !g_Loaded[i]) continue;
		save_player(i);
		update_top(i, false);
		any = true;
	}
	if (!any) return;

	save_top();
	nvault_close(g_Vault);
	g_Vault = nvault_open("klasykcs_rangi");
	if (g_Vault == INVALID_HANDLE)
		set_fail_state("Nie mozna otworzyc nvault klasykcs_rangi");
}

public ev_RoundEnd()
{
	set_task(0.3, "task_Mvp");
}

public task_Mvp()
{
	new mvp = 0, reason[64];

	if (g_BombExploded && g_BombPlanter && is_user_connected(g_BombPlanter))
	{
		mvp = g_BombPlanter;
		copy(reason, charsmax(reason), "za wysadzenie bomby");
	}
	else if (g_BombDefuser && is_user_connected(g_BombDefuser))
	{
		mvp = g_BombDefuser;
		copy(reason, charsmax(reason), "za rozbrojenie bomby");
	}
	else
	{
		new bestKills = 0, bestDmg = 0;
		for (new i = 1; i <= g_MaxPlayers; i++)
		{
			if (!is_user_connected(i)) continue;
			if (g_RoundKills[i] > bestKills || (g_RoundKills[i] == bestKills && g_RoundKills[i] > 0 && g_RoundDmg[i] > bestDmg))
			{
				mvp = i;
				bestKills = g_RoundKills[i];
				bestDmg = g_RoundDmg[i];
			}
		}
		if (mvp)
			formatex(reason, charsmax(reason), "%d %s, %d obrażeń", bestKills, bestKills == 1 ? "frag" : (bestKills < 5 ? "fragi" : "fragów"), bestDmg);
	}

	if (!mvp) return;

	new name[32];
	get_user_name(mvp, name, charsmax(name));
	client_print_color(0, mvp, "%s MVP rundy: ^3%s^1 (%s)", TAG, name, reason);

	if (enough_players() && g_Loaded[mvp])
	{
		g_MVP[mvp]++;
		add_points(mvp, get_pcvar_num(cvPktMVP));
	}
}

/* ---------------- HUD ---------------- */

public task_Hud(taskid)
{
	new id = taskid - TASK_HUD;
	if (!is_user_connected(id) || !g_HudOn[id]) return;

	new target = id;
	if (!is_user_alive(id))
	{
		new spec = entity_get_int(id, EV_INT_iuser2);
		if (spec >= 1 && spec <= g_MaxPlayers && is_user_connected(spec)) target = spec;
	}

	new site[32];
	get_pcvar_string(cvHudSite, site, charsmax(site));

	new next[48];
	if (g_Rank[target] + 1 < sizeof g_RankPoints)
		formatex(next, charsmax(next), "%d / %d", g_Points[target], g_RankPoints[g_Rank[target] + 1]);
	else
		formatex(next, charsmax(next), "%d (MAX)", g_Points[target]);

	new crewTag[16];
	crew_tag(target, crewTag, charsmax(crewTag));

	set_hudmessage(255, 200, 60, 0.01, 0.17, 0, 0.0, 1.1, 0.0, 0.0, -1);

	if (target != id)
	{
		new tname[32];
		get_user_name(target, tname, charsmax(tname));
		ShowSyncHudMsg(id, g_HudSync, "%s^nOglądasz: %s%s^nRanga: %s^nPunkty: %s^nFragi: %d | Zgony: %d",
			site, crewTag, tname, g_RankNames[g_Rank[target]], next, g_Kills[target], g_Deaths[target]);
	}
	else
	{
		new crewLine[32];
		if (crewTag[0]) formatex(crewLine, charsmax(crewLine), "Ekipa: %s^n", crewTag);
		ShowSyncHudMsg(id, g_HudSync, "%s^n%sRanga: %s^nPunkty: %s^nFragi: %d | Zgony: %d | HS: %d",
			site, crewLine, g_RankNames[g_Rank[id]], next, g_Kills[id], g_Deaths[id], g_HS[id]);
	}
}

public cmd_Hud(id)
{
	g_HudOn[id] = !g_HudOn[id];
	client_print_color(id, print_team_default, "%s HUD %s.", TAG, g_HudOn[id] ? "^4włączony^1" : "^3wyłączony^1");
	return PLUGIN_HANDLED;
}

/* ---------------- Komendy ---------------- */

public cmd_Rank(id)
{
	if (!g_Loaded[id])
	{
		client_print_color(id, print_team_default, "%s Twoje statystyki jeszcze się wczytują.", TAG);
		return PLUGIN_HANDLED;
	}

	if (g_Rank[id] + 1 < sizeof g_RankPoints)
		client_print_color(id, print_team_default, "%s Ranga: ^4%s^1 | Punkty: ^4%d^1 | Do awansu (^4%s^1): ^4%d^1 pkt",
			TAG, g_RankNames[g_Rank[id]], g_Points[id], g_RankNames[g_Rank[id] + 1], g_RankPoints[g_Rank[id] + 1] - g_Points[id]);
	else
		client_print_color(id, print_team_default, "%s Ranga: ^4%s^1 | Punkty: ^4%d^1 | Masz najwyższy stopień!", TAG, g_RankNames[g_Rank[id]], g_Points[id]);

	return PLUGIN_HANDLED;
}

public cmd_Stats(id)
{
	if (!g_Loaded[id]) return PLUGIN_HANDLED;

	new time = g_Time[id] + (g_JoinTime[id] ? get_systime() - g_JoinTime[id] : 0);
	new kd[16];
	if (g_Deaths[id]) formatex(kd, charsmax(kd), "%.2f", float(g_Kills[id]) / float(g_Deaths[id]));
	else formatex(kd, charsmax(kd), "%d.00", g_Kills[id]);

	new hsp = g_Kills[id] ? (g_HS[id] * 100 / g_Kills[id]) : 0;

	new motd[1536], len;
	len = formatex(motd, charsmax(motd), "<html><head><meta charset=^"utf-8^"><style>body{background:#14161a;color:#e8dcc0;font-family:Verdana;font-size:13px}td{padding:4px 10px}h2{color:#e0b050}</style></head><body>");
	len += formatex(motd[len], charsmax(motd) - len, "<h2>Twoje statystyki</h2><table>");
	len += formatex(motd[len], charsmax(motd) - len, "<tr><td>Ranga</td><td><b>%s</b></td></tr>", g_RankNames[g_Rank[id]]);
	len += formatex(motd[len], charsmax(motd) - len, "<tr><td>Punkty</td><td>%d</td></tr>", g_Points[id]);
	len += formatex(motd[len], charsmax(motd) - len, "<tr><td>Fragi</td><td>%d</td></tr><tr><td>Zgony</td><td>%d</td></tr>", g_Kills[id], g_Deaths[id]);
	len += formatex(motd[len], charsmax(motd) - len, "<tr><td>K/D</td><td>%s</td></tr><tr><td>Headshoty</td><td>%d (%d%%)</td></tr>", kd, g_HS[id], hsp);
	len += formatex(motd[len], charsmax(motd) - len, "<tr><td>MVP</td><td>%d</td></tr><tr><td>Czas gry</td><td>%d h %d min</td></tr>", g_MVP[id], time / 3600, (time / 60) % 60);
	len += formatex(motd[len], charsmax(motd) - len, "</table></body></html>");

	show_motd(id, motd, "Statystyki");
	return PLUGIN_HANDLED;
}

public cmd_Ranks(id)
{
	new motd[2048], len;
	len = formatex(motd, charsmax(motd), "<html><head><meta charset=^"utf-8^"><style>body{background:#14161a;color:#e8dcc0;font-family:Verdana;font-size:13px}td{padding:3px 12px}h2{color:#e0b050}</style></head><body><h2>Stopnie</h2><table>");
	for (new i = 0; i < sizeof g_RankNames; i++)
		len += formatex(motd[len], charsmax(motd) - len, "<tr><td>%d.</td><td>%s</td><td>%d pkt</td></tr>", i + 1, g_RankNames[i], g_RankPoints[i]);
	len += formatex(motd[len], charsmax(motd) - len, "</table><p>Punkty: frag +%d, HS +%d, podłożenie +%d, rozbrojenie +%d, wybuch +%d, wygrana runda +%d, MVP +%d, śmierć -%d. Liczą się od %d graczy.</p></body></html>",
		get_pcvar_num(cvPktKill), get_pcvar_num(cvPktHS), get_pcvar_num(cvPktPlant), get_pcvar_num(cvPktDefuse),
		get_pcvar_num(cvPktExplode), get_pcvar_num(cvPktWin), get_pcvar_num(cvPktMVP), get_pcvar_num(cvPktDeath), get_pcvar_num(cvMinPlayers));
	show_motd(id, motd, "Stopnie");
	return PLUGIN_HANDLED;
}

public cmd_ResetScore(id)
{
	if (!is_user_connected(id)) return PLUGIN_HANDLED;
	set_user_frags(id, 0);
	cs_set_user_deaths(id, 0);
	// drugi raz, zeby tabela odswiezyla sie u wszystkich
	set_user_frags(id, 0);
	cs_set_user_deaths(id, 0);
	client_print_color(id, print_team_default, "%s Twój wynik na tej mapie został wyzerowany.", TAG);
	return PLUGIN_HANDLED;
}

/* ---------------- TOP 15 ---------------- */

load_top()
{
	g_TopCount = 0;
	new data[192], ts, key[16];
	for (new i = 0; i < TOP_SIZE; i++)
	{
		formatex(key, charsmax(key), "__top_%d", i);
		if (!nvault_lookup(g_Vault, key, data, charsmax(data), ts) || !data[0]) break;

		new sPts[12], sK[12], sD[12], sH[12];
		parse(data, g_TopKey[i], charsmax(g_TopKey[]), g_TopName[i], charsmax(g_TopName[]), sPts, 11, sK, 11, sD, 11, sH, 11);
		g_TopPoints[i] = str_to_num(sPts);
		g_TopKills[i] = str_to_num(sK);
		g_TopDeaths[i] = str_to_num(sD);
		g_TopHS[i] = str_to_num(sH);
		g_TopCount++;
	}
}

save_top()
{
	new data[192], key[16], safeName[32];
	for (new i = 0; i < TOP_SIZE; i++)
	{
		formatex(key, charsmax(key), "__top_%d", i);
		if (i < g_TopCount)
		{
			copy(safeName, charsmax(safeName), g_TopName[i]);
			replace_all(safeName, charsmax(safeName), "^"", "'");
			formatex(data, charsmax(data), "^"%s^" ^"%s^" %d %d %d %d", g_TopKey[i], safeName, g_TopPoints[i], g_TopKills[i], g_TopDeaths[i], g_TopHS[i]);
			nvault_set(g_Vault, key, data);
		}
		else
		{
			nvault_remove(g_Vault, key);
		}
	}
}

update_top(id, bool:save = true)
{
	if (!g_Loaded[id] || !g_Key[id][0] || g_Points[id] <= 0) return;

	// usun stary wpis gracza
	for (new i = 0; i < g_TopCount; i++)
	{
		if (equal(g_TopKey[i], g_Key[id]))
		{
			for (new j = i; j < g_TopCount - 1; j++) copy_top(j, j + 1);
			g_TopCount--;
			break;
		}
	}

	// znajdz pozycje
	new pos = g_TopCount;
	for (new i = 0; i < g_TopCount; i++)
	{
		if (g_Points[id] > g_TopPoints[i]) { pos = i; break; }
	}
	if (pos >= TOP_SIZE) return;

	new last = (g_TopCount < TOP_SIZE) ? g_TopCount : TOP_SIZE - 1;
	for (new j = last; j > pos; j--) copy_top(j, j - 1);

	copy(g_TopKey[pos], charsmax(g_TopKey[]), g_Key[id]);
	get_user_name(id, g_TopName[pos], charsmax(g_TopName[]));
	g_TopPoints[pos] = g_Points[id];
	g_TopKills[pos] = g_Kills[id];
	g_TopDeaths[pos] = g_Deaths[id];
	g_TopHS[pos] = g_HS[id];

	if (g_TopCount < TOP_SIZE) g_TopCount++;
	if (save) save_top();
}

copy_top(to, from)
{
	copy(g_TopKey[to], charsmax(g_TopKey[]), g_TopKey[from]);
	copy(g_TopName[to], charsmax(g_TopName[]), g_TopName[from]);
	g_TopPoints[to] = g_TopPoints[from];
	g_TopKills[to] = g_TopKills[from];
	g_TopDeaths[to] = g_TopDeaths[from];
	g_TopHS[to] = g_TopHS[from];
}

// klient CS pokazuje najwyzej 1536 bajtow okna
#define TOP_MOTD 1536
#define TOP_END  "</table></body></html>"
#define TOP_END_LEN 24

public cmd_Top(id)
{
	// odswiez top o graczy obecnych na serwerze
	for (new i = 1; i <= g_MaxPlayers; i++)
		if (is_user_connected(i) && g_Loaded[i]) update_top(i, false);
	save_top();

	new motd[TOP_MOTD], len;
	len = formatex(motd, charsmax(motd), "<html><head><meta charset=^"utf-8^"><style>body{background:#14161a;color:#e8dcc0;font:12px Verdana}th{color:#e0b050;text-align:left}td,th{padding:3px 8px}</style></head><body>");

	if (!g_TopCount)
	{
		new need = get_pcvar_num(cvMinPlayers), now = count_humans();
		client_print_color(id, print_team_default, "%s TOP 15 jest jeszcze pusty. Punkty liczą się od ^4%d^1 graczy w drużynach, bez botów. Teraz: ^4%d^1.", TAG, need, now);
		formatex(motd[len], charsmax(motd) - len, "<h3>TOP 15 jest jeszcze pusty</h3><p>Nikt nie zdobył jeszcze punktów.</p><p>Punkty liczą się, gdy w drużynach gra co najmniej <b>%d</b> graczy. Boty się nie liczą.</p><p>Teraz w drużynach: <b>%d</b>.</p></body></html>", need, now);
		show_motd(id, motd, "TOP 15 KlasykCS.pl");
		return PLUGIN_HANDLED;
	}

	new row[256], name[96], rowLen;
	len += formatex(motd[len], charsmax(motd) - len, "<table><tr><th>#<th>Nick<th>Ranga<th>Pkt<th>Fragi<th>Zgony<th>HS</tr>");
	for (new i = 0; i < g_TopCount; i++)
	{
		copy(name, charsmax(name), g_TopName[i]);
		cut_utf8(name, 20);
		replace_all(name, charsmax(name), "&", "&amp;");
		replace_all(name, charsmax(name), "<", "&lt;");
		replace_all(name, charsmax(name), ">", "&gt;");
		rowLen = formatex(row, charsmax(row), "<tr><td>%d<td>%s<td>%s<td>%d<td>%d<td>%d<td>%d</tr>",
			i + 1, name, g_RankNames[calc_rank(g_TopPoints[i])], g_TopPoints[i], g_TopKills[i], g_TopDeaths[i], g_TopHS[i]);
		if (len + rowLen + TOP_END_LEN > charsmax(motd)) break;
		len += copy(motd[len], charsmax(motd) - len, row);
	}
	copy(motd[len], charsmax(motd) - len, TOP_END);
	show_motd(id, motd, "TOP 15 KlasykCS.pl");
	return PLUGIN_HANDLED;
}

// skraca napis do max bajtow, nie rozcinajac polskiej litery
cut_utf8(text[], max)
{
	if (strlen(text) <= max) return;
	while (max > 0 && (text[max] & 0xC0) == 0x80) max--;
	text[max] = 0;
}

/* ---------------- Czat z rangami ---------------- */

native bool:klasyk_is_silent_admin(id);   // klasykcs_admin, opcjonalnie

bool:is_silent(id)
	return LibraryExists("klasykcs_admin", LibType_Library) && klasyk_is_silent_admin(id);

// "[TAG] " albo pusty napis
crew_tag(id, out[], len)
{
	new tag[12];
	out[0] = 0;
	if (LibraryExists("klasykcs_ekipy", LibType_Library) && klasyk_get_crew_tag(id, tag, charsmax(tag)))
		formatex(out, len, "[%s] ", tag);
}

public cmd_Say(id)     return handle_say(id, false);
public cmd_SayTeam(id) return handle_say(id, true);

handle_say(id, bool:team)
{
	if (!get_pcvar_num(cvChatPrefix) || !is_user_connected(id)) return PLUGIN_CONTINUE;

	new msg[192];
	read_args(msg, charsmax(msg));
	remove_quotes(msg);
	trim(msg);

	if (!msg[0]) return PLUGIN_HANDLED;
	// komendy i czat admina zostawiamy innym pluginom
	if (msg[0] == '/' || msg[0] == '@' || msg[0] == '!') return PLUGIN_CONTINUE;

	// usun znaki kolorow wstawione przez gracza
	for (new i = 0; msg[i]; i++)
		if (msg[i] >= 1 && msg[i] <= 4) msg[i] = ' ';

	new name[32];
	get_user_name(id, name, charsmax(name));

	new bool:alive = bool:is_user_alive(id);
	new CsTeams:myTeam = cs_get_user_team(id);
	new prefix[48];

	if (myTeam == CS_TEAM_SPECTATOR || myTeam == CS_TEAM_UNASSIGNED)
		copy(prefix, charsmax(prefix), "*SPEC* ");
	else if (!alive)
		copy(prefix, charsmax(prefix), "*NIE ŻYJE* ");

	new teamTag[24];
	if (team)
		copy(teamTag, charsmax(teamTag), myTeam == CS_TEAM_T ? "(TT) " : (myTeam == CS_TEAM_CT ? "(CT) " : "(SPEC) "));

	new zoneTag[40], zoneTitle[32];
	if (LibraryExists("klasykcs_dd2", LibType_Library) && klasyk_get_zone_title(id, zoneTitle, charsmax(zoneTitle)))
		formatex(zoneTag, charsmax(zoneTag), "^4[%s]", zoneTitle);

	new crewTag[16];
	crew_tag(id, crewTag, charsmax(crewTag));

	new adminTag[16];
	new bool:silent = is_silent(id);
	if (silent) copy(adminTag, charsmax(adminTag), "^4[CICHY]");
	else if (get_user_flags(id) & ADMIN_BAN) copy(adminTag, charsmax(adminTag), "^4[ADMIN]");

	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (!is_user_connected(i) || is_user_bot(i)) continue;

		// klasyczne zasady: martwi nie pisza do zywych
		if (!alive && is_user_alive(i)) continue;
		if (team && cs_get_user_team(i) != myTeam) continue;

		client_print_color(i, id, "^1%s%s%s^4[%s]%s^1 %s^3%s^1: %s", prefix, teamTag, (silent && !(get_user_flags(i) & ADMIN_KICK)) ? "" : adminTag, g_RankNames[g_Rank[id]], zoneTag, crewTag, name, msg);
	}

	// log do konsoli serwera
	log_message("^"%s<%d><%s><>^" %s ^"%s^"", name, get_user_userid(id), g_Key[id], team ? "say_team" : "say", msg);

	return PLUGIN_HANDLED_MAIN;
}
