# توليد آلي من ch18_orig.glb (شخصية Mixamo): عظام الجلد الفعلية فقط (52) — بلا HeadTop_End ولا *4 ولا Toe_End لأنها ليست joints في الـ GLB.
# الترتيب هرمي (الأب قبل الابن) ونفس ترتيب SwatBoneData. وضعية الراحة (rest) تُقرأ حيّاً من Skeleton3D عند التشغيل (لا حاجة لـ POS).
extends RefCounted

## ارتفاع Hips في وضعية الراحة (متر) — للمرجع/التحقق فقط؛ النسبة الفعلية تُحسب في CharacterSkin من الهيكلين.
const HIPS_REST_Y: float = 0.9377

const NAMES: Array = ["Hips", "Spine", "Spine1", "Spine2", "Neck", "Head", "LeftShoulder", "LeftArm", "LeftForeArm", "LeftHand", "LeftHandThumb1", "LeftHandThumb2", "LeftHandThumb3", "LeftHandIndex1", "LeftHandIndex2", "LeftHandIndex3", "LeftHandMiddle1", "LeftHandMiddle2", "LeftHandMiddle3", "LeftHandRing1", "LeftHandRing2", "LeftHandRing3", "LeftHandPinky1", "LeftHandPinky2", "LeftHandPinky3", "RightShoulder", "RightArm", "RightForeArm", "RightHand", "RightHandThumb1", "RightHandThumb2", "RightHandThumb3", "RightHandIndex1", "RightHandIndex2", "RightHandIndex3", "RightHandMiddle1", "RightHandMiddle2", "RightHandMiddle3", "RightHandRing1", "RightHandRing2", "RightHandRing3", "RightHandPinky1", "RightHandPinky2", "RightHandPinky3", "LeftUpLeg", "LeftLeg", "LeftFoot", "LeftToeBase", "RightUpLeg", "RightLeg", "RightFoot", "RightToeBase"]
const PARENT: Array = [-1, 0, 1, 2, 3, 4, 3, 6, 7, 8, 9, 10, 11, 9, 13, 14, 9, 16, 17, 9, 19, 20, 9, 22, 23, 3, 25, 26, 27, 28, 29, 30, 28, 32, 33, 28, 35, 36, 28, 38, 39, 28, 41, 42, 0, 44, 45, 46, 0, 48, 49, 50]
