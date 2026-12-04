export const PAUSE_COMMAND = "/pause";

export function isPauseCommand(text: string): boolean {
	return text.trim() === PAUSE_COMMAND;
}
