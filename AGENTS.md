# Agent instructions

- Keep source under MQL4/Experts/MT4BacktestLab and MQL4/Include/MT4BacktestLab.
- Keep replay data bounded by simulation time. Derived periods use only revealed base candles.
- Run scripts/Install-MT4.ps1 for xChief MT4 deployment. Match the terminal data directory by origin.txt or pass TerminalDataDirectory explicitly.
- Promote an EX4 only after a zero-error staged MetaEditor compile. Keep the previous EX4 in the project-root MT4BacktestLab-Backups and verify its hash.
- Publish binaries as release assets. Exclude local sessions, logs, broker data and personal data from Git.
