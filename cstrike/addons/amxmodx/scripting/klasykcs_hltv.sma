/*
 * KlasykCS.pl - nazwa HLTV na serwerze
 * Autor: AK-DeVLab
 * Strona: AK-DevLab.pl
 *
 * HLTV z panelu AceHost wchodzi pod nazwa "HLTV". Wtyczka zmienia ja po stronie
 * serwera, chwile po wejsciu HLTV. Nie rusza polaczenia ani nagrywania.
 * Graczy i botow nie dotyka.
 *
 * Cvar: klasyk_hltv_nazwa "KlasykCS.pl HLTV" (pusta = bez zmiany nazwy)
 *
 * Wymaga: AMX Mod X 1.10, bez dodatkowych modulow
 */

#include <amxmodx>

#define PLUGIN  "KlasykCS HLTV"
#define VERSION "1.0"
#define AUTHOR  "AK-DeVLab"

#define TASK_NAME 7400
#define DELAY     3.0      // HLTV ma najpierw skonczyc wchodzenie

new g_Name;

public plugin_init()
{
	register_plugin(PLUGIN, VERSION, AUTHOR);
	g_Name = register_cvar("klasyk_hltv_nazwa", "KlasykCS.pl HLTV");
}

public client_putinserver(id)
{
	if (is_user_hltv(id)) set_task(DELAY, "task_name", TASK_NAME + id);
}

public client_disconnected(id)
{
	remove_task(TASK_NAME + id);
}

public task_name(id)
{
	id -= TASK_NAME;
	if (!is_user_connected(id) || !is_user_hltv(id)) return;

	new want[32], now[32];
	get_pcvar_string(g_Name, want, charsmax(want));
	trim(want);
	if (!want[0]) return;

	get_user_info(id, "name", now, charsmax(now));
	if (equal(now, want)) return;

	set_user_info(id, "name", want);
	log_amx("HLTV: %s -> %s", now, want);
}
