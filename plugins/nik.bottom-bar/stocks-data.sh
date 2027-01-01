#!/bin/bash
# Fetch stock quotes from Yahoo Finance
# Output per line: SYMBOL|PRICE|CHANGE|CHANGE_PCT|STATE|PREV_CLOSE

SYMBOLS="${STOCK_SYMBOLS:-AAPL GOOGL MSFT AMZN NVDA META TSLA SPY QQQ}"
UA="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36"

for sym in $SYMBOLS; do
  json=$(curl -s --max-time 3 -H "User-Agent: $UA" \
    "https://query1.finance.yahoo.com/v8/finance/chart/$sym?interval=1d&range=1d" 2>/dev/null)

  if [ -z "$json" ]; then
    echo "$sym|--|--|--|--|--"
    continue
  fi

  echo "$json" | python3 -c "
import sys, json
sym = '$sym'
try:
  d = json.load(sys.stdin)
  meta = d['chart']['result'][0]['meta']
  price = meta.get('regularMarketPrice', meta.get('previousClose', meta.get('chartPreviousClose', 0)))
  prev = meta.get('chartPreviousClose', meta.get('previousClose', price))
  change = price - prev
  pct = (change / prev * 100) if prev != 0 else 0
  sign = '+' if change >= 0 else ''
  state = 'up' if change >= 0 else 'down'
  print(f'{sym}|{price:.2f}|{sign}{change:.2f}|{sign}{pct:.2f}%|{state}|{prev:.2f}')
except Exception as e:
  print(f'{sym}|--|--|--|--|--', file=sys.stderr)
  print(f'{sym}|--|--|--|--|--')
" 2>/dev/null
done
