# راهنمای کاربری

## بازپخش

در Inputs نام جلسه، حالت New یا Resume، تاریخ شروع و تایم‌فریم پایه را انتخاب کن. Step Base یک کندل پایه و Step TF یک گام تایم‌فریم نمایشی جلو می‌رود. LIVE نما را به زمان شبیه‌سازی می‌برد و Save Session وضعیت را ذخیره می‌کند.

کلیک روی نام گروه آن را باز یا جمع می‌کند. Shift+Click گروه را به حالت خودکار برمی‌گرداند. پنل Quick از سربرگ جابه‌جا می‌شود.

## معاملهٔ مجازی

ابتدا Strategy و Setup را انتخاب کن. در Market محل SL را انتخاب کن. در Pending به‌ترتیب Entry و SL را کلیک کن. برای ویرایش SL و TP، معامله را از روی برچسب انتخاب کن و خط را بکش. در Quick فرمان Half Close، Break Even یا Close روی پوزیشن انتخاب‌شده اعمال می‌شود. نیمه‌بستن به حداقل حجم و گام حجم نماد وابسته است.

فهرست استراتژی و ستاپ در MQL4/Files/Backtest/StrategySetups.txt با قالب STRATEGY: SETUP_A, SETUP_B است. پس از ویرایش می‌توانی Reload catalog را بزنی.

## ابزار و گزارش

برای فیبوی R/R ابتدا Entry و بعد SL را انتخاب کن. دکمهٔ EMA بر اساس دورهٔ Inputs، با پیش‌فرض ۶۰، خط را روی Close کندل‌های بسته نمایش می‌دهد. از Analytics آمار را باز کن یا Export report را بزن. گزارش‌ها در MQL4/Files/Backtest نوشته می‌شوند.

## Risk/reward on the chart

![Risk/reward levels on the MT4 chart with sample candles](screenshots/rr-v0.11.5.png)
