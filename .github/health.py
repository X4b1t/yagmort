"""Check the deployed guest flow without creating bookings."""
import json
import re
import time
from urllib.request import Request, urlopen

SITE = 'https://x4b1t.github.io/yagmort/'


def read(url, **kwargs):
    with urlopen(Request(url, **kwargs), timeout=12) as response:
        return response.read().decode()


def check():
    html = read(SITE)
    script = re.search(r'src="(data\.js(?:\?v=\d+)?)"', html)[1]
    config = read(SITE + script)
    url, key = [re.search("const SUPABASE_" + k + " = '([^']+)'", config)[1]
                for k in ('URL', 'KEY')]
    if url != 'https://rpjeusybzspgojbwlcdo.supabase.co':
        raise ValueError('Unexpected project')
    headers = {'apikey': key, 'Content-Type': 'application/json'}
    places = json.loads(read(url + '/rest/v1/places?select=id,bookable&active=eq.true',
                             headers=headers))
    pid = next(p['id'] for p in places if p['bookable'] == 'stay')
    dates = json.loads(read(url + '/rest/v1/rpc/busy_dates', headers=headers,
                            data=json.dumps({'pid': pid}).encode()))
    if not isinstance(dates, list) or not all(isinstance(d, str) for d in dates):
        raise ValueError('Invalid calendar')
    print('Site and calendar OK, active rows:', len(places))


if __name__ == '__main__':
    for attempt in range(3):
        try:
            check()
            break
        except Exception:
            if attempt == 2:
                raise
            time.sleep(10)
