import type { Task } from "./model.js";

export function reminderOccurrence(task: Task, now: number): number | null {
  if (task.done || !task.reminderAt) return null;
  const start = new Date(task.reminderAt);
  if (!Number.isFinite(+start) || +start > now) return null;
  if (!task.reminderDays?.length) return task.notified ? null : +start;

  const date = new Date(now);
  date.setHours(12, 0, 0, 0);
  for (let daysBack = 0; daysBack <= 7; daysBack++, date.setDate(date.getDate() - 1)) {
    if (!task.reminderDays.includes(date.getDay())) continue;
    const occurrence = new Date(date.getFullYear(), date.getMonth(), date.getDate(), start.getHours(), start.getMinutes());
    if (+occurrence >= +start && +occurrence <= now && +occurrence > (task.reminderLastAt ?? 0)) return +occurrence;
  }
  return null;
}

export function sameReminder(a: Task, b: Task) {
  return a.reminderAt === b.reminderAt && String(a.reminderDays ?? []) === String(b.reminderDays ?? []);
}
