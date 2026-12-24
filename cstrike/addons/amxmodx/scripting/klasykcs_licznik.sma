/*
 * KlasykCS.pl - Licznik unikalnych graczy
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * Kazda osoba liczy sie raz, po SteamID (a gdy gracz go nie ma, po adresie IP).
 * Boty i HLTV sie nie licza. Wejscie zapisuje sie po 5 s gry na serwerze.
 * Ponowne wejscie po ponad 30 min przerwy to nowe wejscie, zmiana mapy nie.
 *
 * Dane: tabela klasyk_gracze w bazie AmxBans (dostep z cvarow amx_sql_* z sql.cfg).
 * Zapisany jest tylko skrot MD5, bez nicku, SteamID i IP. Te same liczby czyta
 * status.php na klasykcs.pl.
 *
 * Komendy: /gracze, /licznik
 * Cvar: klasyk_licznik_info 1 (0 = bez komunikatow na czacie, komendy dzialaja dalej)
 *
 * Wymaga: AMX Mod X 1.10, modul mysql, wtyczka amxbans_core (wczytuje sql.cfg)
 */

#include <amxmodx>
#include <sqlx>

#define PLUGIN  "KlasykCS Licznik graczy"
#define VERSION "1.0"
#define AUTHOR  "AK-DeVLab"

#define TAG "^4[KlasykCS]^1"

#define TASK_JOIN    8100
#define TASK_REFRESH 8200
#define TASK_AD      8201

#define NEW_VISIT   1800    // sekundy przerwy, po ktorych liczy sie nowe wejscie
#define REFRESH     600.0   // co ile odswiezac czas obecnych graczy
#define ALL_MSG_GAP 60.0    // najczesciej co tyle ogloszenie o nowym graczu
#define AD_MIN      10      // od ilu graczy pokazywac ogloszenie z liczba

new Handle:g_Tuple = Empty_Handle;
new bool:g_Ready;
new g_Key[33][34];
new g_All, g_Today;
new Float:g_NextAllMsg;
new g_MaxPlayers;
new cvInfo;

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	cvInfo = register_cvar("klasyk_licznik_info", "1");

	register_clcmd("say /gracze", "cmd_Count");
	register_clcmd("say_team /gracze", "cmd_Count");
	register_clcmd("say /licznik", "cmd_Count");
	register_clcmd("say_team /licznik", "cmd_Count");

	g_MaxPlayers = get_maxplayers();
}

public plugin_cfg() set_task(3.0, "task_Start");    // po wczytaniu sql.cfg

public plugin_end()
{
	if (g_Tuple != Empty_Handle) SQL_FreeHandle(g_Tuple);
}

public task_Start()
{
	SQL_SetAffinity("mysql");
	g_Tuple = SQL_MakeStdTuple(5);
	SQL_ThreadQuery(g_Tuple, "sql_Created", "CREATE TABLE IF NOT EXISTS klasyk_gracze (id CHAR(32) CHARACTER SET ascii NOT NULL PRIMARY KEY, pierwszy INT UNSIGNED NOT NULL, ostatni INT UNSIGNED NOT NULL, wejscia INT UNSIGNED NOT NULL DEFAULT 1, KEY ostatni (ostatni))");
}

public sql_Created(failstate, Handle:query, error[], errnum, data[], size, Float:queuetime)
{
	if (failed(failstate, error, errnum)) return;

	g_Ready = true;
	for (new id = 1; id <= g_MaxPlayers; id++)
		if (g_Key[id][0] && !task_exists(id + TASK_JOIN)) save_player(id);

	load_stats(0);
	set_task(REFRESH, "task_Refresh", TASK_REFRESH, _, _, "b");
	set_task(420.0, "task_Ad", TASK_AD);
}

bool:failed(failstate, const error[], errnum)
{
	if (failstate == TQUERY_SUCCESS) return false;
	log_amx("Licznik: blad bazy %d: %s", errnum, error);
	return true;
}

/* ---------------- Zapis ---------------- */

public client_putinserver(id)
{
	g_Key[id][0] = 0;
	if (is_user_bot(id) || is_user_hltv(id)) return;
	set_task(5.0, "task_Join", id + TASK_JOIN);
}

public client_disconnected(id)
{
	remove_task(id + TASK_JOIN);
	g_Key[id][0] = 0;
}

public task_Join(taskid)
{
	new id = taskid - TASK_JOIN;
	if (!is_user_connected(id)) return;

	new who[64];
	get_user_authid(id, who, charsmax(who));
	// numery wspolne dla wielu graczy nie rozrozniaja osob
	if (!who[0] || containi(who, "_LAN") != -1 || containi(who, "PENDING") != -1
		|| equal(who, "UNKNOWN") || equal(who, "BOT") || equal(who, "HLTV"))
	{
		get_user_ip(id, who, charsmax(who), 1);
	}
	hash_string(who, Hash_Md5, g_Key[id], charsmax(g_Key[]));

	if (g_Ready) save_player(id);
}

save_player(id)
{
	new q[320], data[1];
	data[0] = get_user_userid(id);
	// wejscia musza byc przed ostatni: MySQL liczy przypisania po kolei
	formatex(q, charsmax(q), "INSERT INTO klasyk_gracze (id, pierwszy, ostatni) VALUES ('%s', UNIX_TIMESTAMP(), UNIX_TIMESTAMP()) ON DUPLICATE KEY UPDATE wejscia = wejscia + (ostatni + %d < UNIX_TIMESTAMP()), ostatni = UNIX_TIMESTAMP()", g_Key[id], NEW_VISIT);
	SQL_ThreadQuery(g_Tuple, "sql_Saved", q, data, sizeof data);
}

public sql_Saved(failstate, Handle:query, error[], errnum, data[], size, Float:queuetime)
{
	if (failed(failstate, error, errnum)) return;
	// 1 = nowy wiersz, czyli pierwszy raz na serwerze
	load_stats(SQL_AffectedRows(query) == 1 ? data[0] : 0);
}

public task_Refresh()
{
	new q[1400], len, count;
	len = copy(q, charsmax(q), "UPDATE klasyk_gracze SET ostatni = UNIX_TIMESTAMP() WHERE id IN (");
	for (new id = 1; id <= g_MaxPlayers; id++)
	{
		if (!g_Key[id][0]) continue;
		len += formatex(q[len], charsmax(q) - len, "%s'%s'", count++ ? "," : "", g_Key[id]);
	}
	if (count)
	{
		copy(q[len], charsmax(q) - len, ")");
		SQL_ThreadQuery(g_Tuple, "sql_Refreshed", q);
	}
	else load_stats(0);
}

public sql_Refreshed(failstate, Handle:query, error[], errnum, data[], size, Float:queuetime)
{
	if (!failed(failstate, error, errnum)) load_stats(0);
}

/* ---------------- Liczby ---------------- */

load_stats(newcomer)
{
	new data[1];
	data[0] = newcomer;
	SQL_ThreadQuery(g_Tuple, "sql_Stats", "SELECT COUNT(*), COALESCE(SUM(ostatni >= UNIX_TIMESTAMP(CURDATE())), 0) FROM klasyk_gracze", data, sizeof data);
}

public sql_Stats(failstate, Handle:query, error[], errnum, data[], size, Float:queuetime)
{
	if (failed(failstate, error, errnum) || !SQL_NumResults(query)) return;

	g_All = SQL_ReadResult(query, 0);
	g_Today = SQL_ReadResult(query, 1);

	if (data[0] && get_pcvar_num(cvInfo)) greet(data[0]);
}

greet(userid)
{
	new id = find_player("k", userid);
	if (!id) return;

	client_print_color(id, print_team_default, "%s Jesteś ^4%d.^1 graczem w historii serwera. Miłej gry!", TAG, g_All);

	new Float:now = get_gametime();
	if (now < g_NextAllMsg) return;

	new name[32];
	get_user_name(id, name, charsmax(name));
	for (new i = 1; i <= g_MaxPlayers; i++)
	{
		if (i == id || !is_user_connected(i) || is_user_bot(i)) continue;
		client_print_color(i, print_team_default, "%s ^3%s^1 gra u nas pierwszy raz. To nasz ^4%d.^1 gracz!", TAG, name, g_All);
		g_NextAllMsg = now + ALL_MSG_GAP;
	}
}

public task_Ad()
{
	if (g_All >= AD_MIN && get_pcvar_num(cvInfo)) print_count(0);
}

public cmd_Count(id)
{
	if (g_All) print_count(id);
	else client_print_color(id, print_team_default, "%s Licznik jeszcze się wczytuje. Spróbuj za chwilę.", TAG);
	return PLUGIN_HANDLED;
}

print_count(id)
	client_print_color(id, print_team_default, "%s Unikalni gracze na serwerze: ^4%d^1, dziś: ^4%d^1. Licznik jest też na ^4KlasykCS.pl", TAG, g_All, g_Today);
