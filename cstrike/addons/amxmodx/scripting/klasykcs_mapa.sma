/*
 * KlasykCS.pl - Głosowanie na koniec mapy: zwykłe czy zimowe DD2
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * Gdy do końca mapy zostają 2 minuty, gracze wybierają klawiszem 8 lub 9
 * (te klawisze nie zmieniają broni). Można też wpisać /dd2 albo /zima.
 * Wynik trafia do amx_nextmap, a samą zmianę mapy robi nextmap.amxx.
 *
 * Remis: zostaje obecna mapa. Brak głosów: zwykłe de_dust2.
 * Bez pliku zimowej mapy na serwerze wtyczka nic nie robi.
 *
 * Cvary: klasyk_mapa_glosowanie 1 (0 = wyłącz), klasyk_mapa_czas 20 (sekundy)
 * Admin (ADMIN_MAP): amx_glosowanie_mapa - głosowanie od razu
 *
 * Wymaga: AMX Mod X 1.10, nextmap.amxx, mp_timelimit większe od 0
 */

#include <amxmodx>
#include <amxmisc>

#define PLUGIN  "KlasykCS Mapa"
#define VERSION "1.0"
#define AUTHOR  "AK-DeVLab"

#define TAG "^4[KlasykCS]^1"

#define MENU_NAME  "KlasykMapa"
#define TASK_CHECK 9100
#define TASK_VOTE  9200
#define START_LEFT 120      // ile sekund przed końcem mapy

enum { CLASSIC = 0, WINTER, MAPS };

new const g_Map[MAPS][]  = { "de_dust2", "de_dust2_snow" };
new const g_Name[MAPS][] = { "Zwykłe DD2", "Zimowe DD2" };

new bool:g_Done, bool:g_Active;
new g_Left;
new g_Vote[MAX_PLAYERS + 1];
new cvOn, cvTime;

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);

	cvOn   = register_cvar("klasyk_mapa_glosowanie", "1");
	cvTime = register_cvar("klasyk_mapa_czas", "20");

	register_menucmd(register_menuid(MENU_NAME), MENU_KEY_8 | MENU_KEY_9, "menu_Vote");
	register_clcmd("say /dd2", "cmd_Classic");
	register_clcmd("say_team /dd2", "cmd_Classic");
	register_clcmd("say /zima", "cmd_Winter");
	register_clcmd("say_team /zima", "cmd_Winter");
	register_concmd("amx_glosowanie_mapa", "cmd_Start", ADMIN_MAP, "- głosowanie: zwykłe czy zimowe DD2");

	set_task(5.0, "task_Check", TASK_CHECK, .flags = "b");
}

public client_putinserver(id) g_Vote[id] = -1;
public client_disconnected(id) g_Vote[id] = -1;

public task_Check()
{
	if (g_Done || g_Active || !get_pcvar_num(cvOn)) return;
	if (get_cvar_float("mp_timelimit") <= 0.0) return;

	new left = get_timeleft();
	if (left > 0 && left <= START_LEFT) start_vote();
}

public cmd_Start(id, level, cid)
{
	if (!cmd_access(id, level, cid, 1)) return PLUGIN_HANDLED;

	if (g_Active) console_print(id, "[KlasykCS] Głosowanie już trwa.");
	else if (!start_vote()) console_print(id, "[KlasykCS] Brak mapy %s na serwerze.", g_Map[WINTER]);
	else console_print(id, "[KlasykCS] Głosowanie rozpoczęte.");
	return PLUGIN_HANDLED;
}

bool:start_vote()
{
	g_Done = true;
	if (!is_map_valid(g_Map[WINTER])) return false;

	arrayset(g_Vote, -1, sizeof g_Vote);
	g_Left = clamp(get_pcvar_num(cvTime), 10, 60);
	g_Active = true;
	client_print_color(0, print_team_default, "%s Jaka następna mapa? ^4/dd2^1 zwykłe, ^4/zima^1 zimowe. Masz %d s.", TAG, g_Left);
	task_Vote();
	set_task(1.0, "task_Vote", TASK_VOTE, .flags = "b");
	return true;
}

public task_Vote()
{
	if (g_Left <= 0)
	{
		finish_vote();
		return;
	}
	for (new id = 1; id <= MaxClients; id++) show_vote(id);
	g_Left--;
}

show_vote(id)
{
	if (!is_user_connected(id) || is_user_bot(id) || is_user_hltv(id) || g_Vote[id] != -1) return;

	// cudzego otwartego menu nie zamykamy, zostaje /dd2 i /zima
	new menu, keys;
	if (get_user_menu(id, menu, keys) && menu != get_user_menuid_own()) return;

	new n[MAPS], body[192];
	count_votes(n);
	formatex(body, charsmax(body), "\yNastępna mapa? \d(%d s)^n^n\r8. \w%s \d(%d)^n\r9. \w%s \d(%d)",
		g_Left, g_Name[CLASSIC], n[CLASSIC], g_Name[WINTER], n[WINTER]);
	show_menu(id, MENU_KEY_8 | MENU_KEY_9, body, 2, MENU_NAME);
}

get_user_menuid_own()
{
	static own;
	if (!own) own = register_menuid(MENU_NAME);
	return own;
}

public menu_Vote(id, key)
{
	cast(id, key == 7 ? CLASSIC : WINTER);
	return PLUGIN_HANDLED;
}

public cmd_Classic(id) return say_vote(id, CLASSIC);
public cmd_Winter(id)  return say_vote(id, WINTER);

say_vote(id, m)
{
	if (!g_Active) client_print_color(id, print_team_default, "%s Głosowanie na mapę jest pod koniec każdej mapy.", TAG);
	else cast(id, m);
	return PLUGIN_HANDLED;
}

cast(id, m)
{
	if (!g_Active) return;
	g_Vote[id] = m;
	client_print_color(id, print_team_default, "%s Twój głos: ^4%s^1.", TAG, g_Name[m]);
}

count_votes(n[MAPS])
{
	for (new id = 1; id <= MaxClients; id++)
		if (is_user_connected(id) && g_Vote[id] != -1) n[g_Vote[id]]++;
}

finish_vote()
{
	remove_task(TASK_VOTE);
	g_Active = false;

	new n[MAPS], map[32], win = CLASSIC;
	count_votes(n);
	get_mapname(map, charsmax(map));

	if (n[WINTER] > n[CLASSIC]) win = WINTER;
	else if (n[WINTER] && n[WINTER] == n[CLASSIC] && equali(map, g_Map[WINTER])) win = WINTER;

	set_cvar_string("amx_nextmap", g_Map[win]);
	client_print_color(0, print_team_default, "%s Następna mapa: ^4%s^1 (zwykłe %d, zimowe %d).", TAG, g_Name[win], n[CLASSIC], n[WINTER]);
	log_amx("Glosowanie: %s (zwykle %d, zimowe %d)", g_Map[win], n[CLASSIC], n[WINTER]);
}
