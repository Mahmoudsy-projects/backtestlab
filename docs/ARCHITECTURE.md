# Technical architecture

## Build

Use MetaEditor for MetaTrader 4 on Windows. Copy the project headers into the terminal data directory and compile MQL4/Experts/MT4BacktestLab/MT4BacktestLab_Phase1.mq4. The bundled installer stages the build before replacing an installed binary. Canvas/Canvas.mqh and its standard transitive includes come from MT4.

## Replay and execution

HistorySandbox exposes base candles through the simulation cursor and derives supported display periods. ChartCanvasRenderer paints the reconstructed chart. VirtualExecution manages simulated Market and Pending orders, quote-based fills and stops. SessionSerializer persists session state and validates it against the trade CSV.

## Reporting

MarketSchedule resolves trading sessions and Key Time markers. LabAnalytics combines completed trade events, applies filters and produces CSV reports and standalone HTML. Historical prices and order data stay in the terminal data directory.
