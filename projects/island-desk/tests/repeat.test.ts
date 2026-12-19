import test from "node:test";
import assert from "node:assert/strict";
import { completeTask, defaults, nextDue, validateStore, type Task } from "../shared/model.js";
import { emptyPocket, reduce } from "../shared/actions.js";

const task = (extra: Partial<Task> = {}): Task => ({ id: "task-123456", text: "Water plants", done: false, priority: "medium", due: "2026-12-18", reminderAt: "", notified: false, createdAt: 1, ...extra });

test("repeat dates roll forward by day, weekday, week and month", () => {
  assert.equal(nextDue("2026-12-31", "daily"), "2027-01-01");
  assert.equal(nextDue("2026-12-18", "weekdays"), "2026-12-21"); // Friday -> Monday
  assert.equal(nextDue("2026-12-18", "weekly"), "2026-12-25");
  assert.equal(nextDue("2027-01-31", "monthly"), "2027-02-28");
  assert.equal(nextDue("2026-12-15", "monthly"), "2027-01-15");
});

test("completing a repeating task reopens it at the next date after today", () => {
  const next = completeTask(task({ repeat: "daily", due: "2026-12-10", reminderAt: "2026-12-10T09:00", notified: true }), "2026-12-19");
  assert.equal(next.done, false);
  assert.equal(next.due, "2026-12-20");
  assert.equal(next.reminderAt, "2026-12-20T09:00");
  assert.equal(next.notified, false);
  assert.equal(completeTask(task(), "2026-12-19").done, true);
});

test("phone completions roll repeating tasks, and backups keep the repeat", () => {
  const data = { ...emptyPocket(), tasks: [task({ repeat: "weekly" })] };
  const after = reduce(data, { type: "task-save", task: { id: "task-123456", done: true } }, new Date(2026, 11, 19, 12).getTime(), () => "new-id-0001");
  assert.equal(after.tasks[0].done, false);
  assert.equal(after.tasks[0].due, "2026-12-25");
  const store = { ...defaults(), tasks: [task({ repeat: "monthly" })] };
  assert.equal(validateStore(JSON.parse(JSON.stringify(store))).tasks[0].repeat, "monthly");
  assert.throws(() => validateStore({ ...store, tasks: [task({ repeat: "hourly" as never })] }));
});
