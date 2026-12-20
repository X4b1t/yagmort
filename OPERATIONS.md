# Доступность парка

GitHub Actions → Park health проверяет сайт, активный каталог и busy_dates в 00:23, 06:23, 12:23 и 18:23 UTC. Возможны задержки. После трёх неудач открывается GitHub Issue, следующая успешная проверка закрывает её. Для личных уведомлений включите Watch → Custom → Issues. Для ручной проверки выберите Run workflow.

GitHub может выключить расписание после 60 дней без активности в публичном репозитории. Проверьте дату последнего запуска в Actions, при необходимости нажмите Enable workflow. При паузе проекта в Supabase выполните Restore и повторите проверку. Сайт перепроверяет связь каждые 30 секунд после ошибки. Если запрос прервался при отправке, сначала проверьте наличие заявки в админке.

## Внутренние снимки

В действующем проекте Supabase задание park-daily выполняется в 01:17 UTC. Снимок занимает одну из семи ячеек по дню UTC. Повторный запуск в тот же день заменит его. При остановке проекта задание не работает.

Проверка через SQL Editor от имени владельца без вывода личных данных

```sql
select taken, jsonb_array_length(data->'places') as places,
       jsonb_array_length(data->'bookings') as bookings
from park_archive.daily order by taken desc;

select start_time, status from cron.job_run_details
where jobid = (select jobid from cron.job where jobname = 'park-daily')
order by start_time desc limit 10;
```

Для восстановления выберите снимок до ошибки. Пример проверки строк в формате исходной таблицы без изменения рабочей базы

```sql
with snapshot as (select data from park_archive.daily order by taken desc limit 1)
select count(*) from snapshot s,
lateral jsonb_populate_recordset(null::public.bookings, s.data->'bookings') b;
```

Аналогично доступны public.places, public.admins, booking_private.members, booking_private.member_bookings и booking_private.capacities. Ключ JSON соответствует имени таблицы без схемы. Перед записью сравните строки по ключам в отдельной базе, сохраните текущие данные и проверьте связи. Экспорт содержит персональные данные, храните его в закрытом зашифрованном хранилище. Снимки не включают Supabase Auth, файлы Storage и схему БД. Они не защищают от удаления проекта.
