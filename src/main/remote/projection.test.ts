import { describe, expect, it } from "vitest";
import type { SessionMessage } from "../../shared/schemas/claude_session";
import {
	permissionKindOf,
	projectMessage,
	projectTranscript,
	summarizeSchedule,
	summarizeSession,
	toolSummaryOf,
	TOOL_SUMMARY_MAX,
} from "./projection";
import { makeSchedule, makeSession, userMessage } from "./testDeps";

function assistant(id: string, content: unknown, parent: string | null = null): SessionMessage {
	return {
		id,
		role: "assistant",
		ts: 3_000,
		content: { type: "assistant", parent_tool_use_id: parent, message: { role: "assistant", content } },
	};
}

function toolResult(id: string, toolUseId: string, isError: boolean, content: unknown, parent: string | null = null): SessionMessage {
	return {
		id,
		role: "user",
		ts: 4_000,
		content: {
			type: "user",
			parent_tool_use_id: parent,
			message: {
				role: "user",
				content: [{ type: "tool_result", tool_use_id: toolUseId, is_error: isError, content }],
			},
		},
	};
}

describe("projectMessage", () => {
	it("projects human text turns", () => {
		expect(projectMessage(userMessage("u1", "Hello there"))).toEqual([
			{ id: "u1", ts: 2_000, kind: "user", text: "Hello there" },
		]);
	});

	it("projects assistant text and thinking blocks", () => {
		const items = projectMessage(
			assistant("a1", [
				{ type: "thinking", thinking: "Let me think" },
				{ type: "text", text: "Here is the answer" },
				{ type: "redacted_thinking", data: "xxx" },
			]),
		);
		expect(items).toEqual([
			{ id: "a1:0", ts: 3_000, kind: "thinking", text: "Let me think" },
			{ id: "a1:1", ts: 3_000, kind: "assistant", text: "Here is the answer" },
		]);
	});

	it("gives tool_use items a name and main-argument summary", () => {
		const [read] = projectMessage(
			assistant("a2", [{ type: "tool_use", id: "t1", name: "Read", input: { file_path: "/a/b.ts" } }]),
		);
		expect(read).toMatchObject({ kind: "tool", toolName: "Read", toolSummary: "/a/b.ts" });
		const [bash] = projectMessage(
			assistant("a3", [{ type: "tool_use", id: "t2", name: "Bash", input: { command: "npm   test\n--run", description: "Run tests" } }]),
		);
		expect(bash.toolSummary).toBe("npm test --run");
		const [none] = projectMessage(assistant("a4", [{ type: "tool_use", id: "t3", name: "TodoWrite", input: { todos: [] } }]));
		expect(none.toolSummary).toBeUndefined();
		expect(none.text).toBe("");
	});

	it("caps tool summaries at 200 characters", () => {
		const summary = toolSummaryOf({ command: "x".repeat(500) });
		expect(summary?.length).toBe(TOOL_SUMMARY_MAX);
		expect(toolSummaryOf({ url: "https://example.com" })).toBe("https://example.com");
		expect(toolSummaryOf({ pattern: "foo.*" })).toBe("foo.*");
		expect(toolSummaryOf("nope")).toBeUndefined();
	});

	it("emits a failed tool_result as an error tool item when the tool_use is unknown", () => {
		const items = projectMessage(toolResult("r1", "t9", true, [{ type: "text", text: "boom" }]));
		expect(items).toEqual([
			{ id: "r1:0", ts: 4_000, kind: "tool", text: "boom", toolName: "Tool", isError: true },
		]);
	});

	it("drops successful tool results", () => {
		expect(projectMessage(toolResult("r2", "t1", false, "ok"))).toEqual([]);
	});

	it("drops subagent traffic", () => {
		expect(projectMessage(assistant("a5", [{ type: "text", text: "sub" }], "toolu_1"))).toEqual([]);
		expect(projectMessage(assistant("a6", [{ type: "tool_use", id: "x", name: "Read", input: {} }], "toolu_1"))).toEqual([]);
		expect(projectMessage(toolResult("r3", "x", true, "err", "toolu_1"))).toEqual([]);
	});

	it("turns interrupt and auto-resume turns into markers", () => {
		const interrupt: SessionMessage = {
			id: "m1",
			role: "user",
			ts: 5,
			content: {
				type: "user",
				parent_tool_use_id: null,
				message: { role: "user", content: [{ type: "text", text: "[Request interrupted by user]" }] },
			},
		};
		expect(projectMessage(interrupt)).toEqual([
			{ id: "m1", ts: 5, kind: "marker", text: "Request interrupted by user" },
		]);
		expect(projectMessage(userMessage("m2", "[Continuing after switching model]"))[0]).toMatchObject({
			kind: "marker",
			text: "Continuing after switching model",
		});
	});

	it("drops injected user prose and system/result rows", () => {
		const injected: SessionMessage = {
			id: "i1",
			role: "user",
			ts: 1,
			content: {
				type: "user",
				parent_tool_use_id: null,
				message: { role: "user", content: [{ type: "text", text: "Base directory for this skill" }] },
			},
		};
		expect(projectMessage(injected)).toEqual([]);
		expect(projectMessage({ id: "s", role: "system", ts: 1, content: { type: "system" } })).toEqual([]);
		expect(projectMessage({ id: "r", role: "result", ts: 1, content: { type: "result" } })).toEqual([]);
	});

	it("never throws on malformed content", () => {
		const bad: unknown[] = [
			{ id: "b1", role: "assistant", ts: 1, content: null },
			{ id: "b2", role: "assistant", ts: 1, content: "string" },
			{ id: "b3", role: "assistant", ts: 1, content: { message: { content: [null, 4, "x", { type: "tool_use" }] } } },
			{ id: "b4", role: "user", ts: 1, content: { message: { content: { weird: true } } } },
			{ id: "b5", role: "user", ts: 1, content: { message: { content: [{ type: "tool_result", is_error: true, content: { a: 1 } }] } } },
			{ id: "b6", role: "user", ts: 1 },
			null,
			42,
		];
		for (const message of bad) {
			expect(() => projectMessage(message as SessionMessage)).not.toThrow();
		}
		expect(() => projectTranscript(null as never)).not.toThrow();
		const [unnamed] = projectMessage(bad[2] as SessionMessage);
		expect(unnamed).toMatchObject({ kind: "tool", toolName: "Tool" });
	});
});

describe("projectTranscript", () => {
	it("marks the matching tool item as failed instead of adding a row", () => {
		const items = projectTranscript([
			userMessage("u1", "Run it"),
			assistant("a1", [{ type: "tool_use", id: "t1", name: "Bash", input: { command: "make" } }]),
			toolResult("r1", "t1", true, "make: *** failed"),
			assistant("a2", [{ type: "text", text: "It failed." }]),
		]);
		expect(items.map((i) => i.kind)).toEqual(["user", "tool", "assistant"]);
		expect(items[1]).toMatchObject({ toolName: "Bash", toolSummary: "make", isError: true, text: "make: *** failed" });
	});
});

describe("summaries", () => {
	it("summarizes a session", () => {
		const summary = summarizeSession(
			makeSession({ scheduleId: "x", model: "claude-opus", messages: [userMessage("u", "hi", 9_000)] }),
			2,
		);
		expect(summary).toEqual({
			id: "s1",
			title: "Fix the bug",
			status: "done",
			mode: "plan",
			cwd: "/Users/me/proj",
			folderName: "proj",
			model: "claude-opus",
			updatedAt: 9_000,
			pendingPermissions: 2,
			isScheduled: true,
			group: null,
			worktree: null,
		});
	});

	it("summarizes a schedule with its timing label", () => {
		const summary = summarizeSchedule(
			makeSchedule({ status: { color: "yellow", line: "run failed", at: 7, sessionId: "s" }, lastFiredAt: 6 }),
			true,
		);
		expect(summary).toEqual({
			id: "sch1",
			name: "Nightly",
			enabled: true,
			timingLabel: "Every hour",
			nextRunAt: 5_000,
			lastStatus: { color: "yellow", line: "run failed", at: 7 },
			lastRunAt: 6,
			running: true,
			title: "Nightly",
			prompt: "Run the nightly checks",
			cwd: "/Users/me/proj",
			folderName: "proj",
			model: null,
			kind: { type: "repeat", everyMs: 3_600_000 },
			babysit: null,
			alwaysShowStatus: false,
			chimeOnYellow: false,
			chimeOnRed: false,
			sessionId: null,
			lastSkipReason: null,
			lastError: null,
			group: null,
		});
		expect(
			summarizeSchedule(makeSchedule(), false, 0, {
				id: "g1",
				name: "Monitors",
				color: "blue",
				createdAt: 3,
				collapsed: true,
			}).group,
		).toEqual({ id: "g1", name: "Monitors", color: "blue", createdAt: 3 });
		expect(summarizeSchedule(makeSchedule({ title: " ", nextFireAt: undefined }), false)).toMatchObject({
			name: "Run the nightly checks",
			nextRunAt: null,
			lastStatus: null,
			lastRunAt: null,
		});
	});

	it("classifies permission kinds", () => {
		expect(permissionKindOf("ExitPlanMode")).toBe("plan");
		expect(permissionKindOf("AskUserQuestion")).toBe("question");
		expect(permissionKindOf("Bash")).toBe("tool");
	});
});
