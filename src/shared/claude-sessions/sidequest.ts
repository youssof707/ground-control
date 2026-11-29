const SIDEQUEST_TITLE_PREFIX = "Sidequest: ";

export function sidequestTitle(title: string): string {
	let base = title;
	while (base.startsWith(SIDEQUEST_TITLE_PREFIX)) {
		base = base.slice(SIDEQUEST_TITLE_PREFIX.length);
	}
	return `${SIDEQUEST_TITLE_PREFIX}${base}`;
}

export function hasConversation(
	messages: readonly { role: string }[] | undefined,
): boolean {
	return !!messages?.some((m) => m.role === "user" || m.role === "assistant");
}
