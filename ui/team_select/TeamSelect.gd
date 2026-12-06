extends "res://ui/team_select/TeamWait.gd"
class_name TeamSelect
## واجهة اختيار الفريق (ماب الـFPS 4 ضد 4): الفريق الأحمر / الفريق الأزرق / اللعب ضد الروبوت.
## كل شيء مرسوم بالكود (لا يحتاج أي صور): خلفية مائلة حمراء وزرقاء، جزيئات، خط قطع متوهج، بطاقتان بأربع خانات لاعبين، شارة VS دوّارة.
##
## الاستخدام (من MainMenu بعد انتهاء شاشة التحميل):
##   var ts := TeamSelect.new()
##   get_tree().root.add_child(ts)
##   ts.open("اسم الماب", "اسم اللاعب", in_room)          # الأنميشن يبدأ فوراً
##   ts.open("اسم الماب", "اسم اللاعب", in_room, true)     # يجهّز الواجهة مخفية، والأنميشن يبدأ لما تنادي ts.start_intro()
##   var team: String = await ts.team_chosen        # "red" / "blue" / "bots"
##
## تحديث القائمة الحية (من الشبكة لاحقاً):  ts.set_roster([{"name": "علي", "me": false}], [])
##
## ملاحظة: زر الروبوت موجود لكنه مقفل (قريباً) حتى تشغّل BOTS_ENABLED.

## الكود مقسم في ui/team_select/ (سلسلة وراثة)
