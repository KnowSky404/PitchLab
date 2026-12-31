import { tr } from "./locale";
export const local = {
  title: tr("音高与振幅记录", "Pitch and amplitude records"),
  scope: tr(
    "音高与振幅记录单独管理。本页的导入、导出、清空和同步均不包含它们。",
    "Pitch and amplitude records are separate. Import, export, clear and sync here exclude them.",
  ),
  privacy: tr(
    "仅限当前浏览器。与其他训练记录分开，不参与同步或跨平台交换。数据包括时间、音调参数、音量、采样率、回答、反应时间与重播次数，不含录音。同源网页代码可读取。浏览器可能清除记录。",
    "Stored only in this browser, separate from other training, sync and exchange. Includes timestamps, tone settings, volume, sample rate, answers, response times and replays. No recordings. Same-origin code can read these records. The browser may evict them.",
  ),
  permission: tr(
    "允许本次访问本机音高与振幅记录",
    "Allow access to local comparison records this time",
  ),
  preview: tr("预览本机保存", "Preview local save"),
  confirmSave: tr("确认保存本组", "Confirm save"),
  saved: tr("本组已写入本机。", "This block was saved locally."),
  present: tr(
    "核对时已存在相同记录，未重复写入。",
    "An identical record was already present at review. No duplicate was added.",
  ),
  unavailable: tr(
    "无法验证本组完整的计时或播放信息，不能保存。",
    "Save unavailable because the complete timing or playback details could not be validated.",
  ),
  unsaved: tr(
    "离开或返回选择将丢弃未保存的结果。",
    "Leaving or returning to setup discards unsaved results.",
  ),
  invalid: tr(
    "操作未能确认。请检查文件格式、记录冲突、浏览器权限及剩余空间。重新读取本机记录后再试。",
    "Could not verify the operation. Check the file format, conflicts, browser access and free space. Read the local records again before retrying.",
  ),
  revoked: tr(
    "本次授权已结束。若刚确认过操作，请重新读取并核对结果。",
    "Access ended. If you just confirmed a change, reopen the records to check the outcome.",
  ),
  stale: tr("本机记录已变化。请重新读取并核对。", "Local records changed. Reopen them to review."),
  wait: tr("正在核对本机记录…", "Checking local records…"),
  cancel: tr("取消本次操作", "Cancel this action"),
  open: tr("读取本机记录", "Read local records"),
  empty: tr("当前筛选下没有记录。", "No records match this view."),
  all: tr("全部", "All"),
  selected: tr("已选", "Selected"),
  count: tr("本机总数", "Local total"),
  selectedDownload: tr("导出已选 JSON", "Export selected JSON"),
  download: tr("导出全部 JSON", "Export all JSON"),
  exportNotice: tr(
    "备份为明文 JSON，请妥善保管。仅导入可信的原始文件。导入可验证格式，不能证明来源或作答真实性。",
    "Backups are plain JSON. Keep them private. Import trusted originals only. Validation cannot prove who created the file or how anyone answered.",
  ),
  requested: tr("已请求下载，请核对文件。", "Download requested. Check the file."),
  import: tr("预览恢复 JSON", "Preview JSON restore"),
  add: tr("新增", "Additions"),
  duplicates: tr("相同记录", "Identical"),
  restore: tr("确认恢复", "Confirm restore"),
  remove: tr("删除此组", "Delete block"),
  one: tr(
    "仅删除以下一组本机音高与振幅记录。此操作不可撤销。",
    "Only this local comparison block will be deleted. This cannot be undone.",
  ),
  confirmRemove: tr("确认删除此组", "Confirm delete"),
  clear: tr("清空全部音高与振幅记录", "Clear all comparison records"),
  confirmClear: tr("确认全部清空", "Confirm clear all"),
  every: tr(
    "包括筛选隐藏的所有本机音高与振幅记录。此操作不可撤销。",
    "Includes comparison records hidden by filters. This cannot be undone.",
  ),
  done: tr(
    "操作已提交。请重新读取以查看最新记录。",
    "Change committed. Read again for the latest records.",
  ),
  id: tr("本组编号", "Block ID"),
  discard: tr(
    "返回选择？本页结果将被丢弃，本机记录不受影响。",
    "Return to setup and discard the on-screen result? Stored records will remain.",
  ),
  details: tr("保存内容", "Data to save"),
  time: tr("用时", "Elapsed"),
  response: tr("选择", "Choice"),
};
