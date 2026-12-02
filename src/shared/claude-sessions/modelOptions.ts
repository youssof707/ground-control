import {
	identityMatches,
	parseModelIdentity,
	parseOptionIdentity,
} from "./sessionModel";

export interface ModelOption {
	value: string | undefined;
	displayName: string;
	description?: string;
}

export interface ModelRow {
	key: string;
	dispatchValue: string | undefined;
	title: string;
	subtitle: string | undefined;
	selected: boolean;
}

function firstSegment(description: string | undefined): string | undefined {
	if (!description) return undefined;
	const idx = description.indexOf(" · ");
	const head = (idx === -1 ? description : description.slice(0, idx)).trim();
	return head.length > 0 ? head : undefined;
}

function dedupeLatest(options: ModelOption[]): ModelOption[] {
	const result: ModelOption[] = [];
	const slotByFamily = new Map<string, number>();
	for (const o of options) {
		const id =
			o.value === "default"
				? null
				: parseOptionIdentity(o.value, o.description, o.displayName);
		if (!id || id.major === undefined) {
			result.push(o);
			continue;
		}
		const key = `${id.family}${id.oneM ? "[1m]" : ""}`;
		const slot = slotByFamily.get(key);
		if (slot === undefined) {
			slotByFamily.set(key, result.length);
			result.push(o);
			continue;
		}
		const incumbent = result[slot];
		const incumbentId = parseOptionIdentity(
			incumbent.value,
			incumbent.description,
			incumbent.displayName,
		);
		const better =
			incumbentId?.major === undefined ||
			id.major > incumbentId.major ||
			(id.major === incumbentId.major &&
				(id.minor ?? -1) > (incumbentId.minor ?? -1));
		if (better) result[slot] = o;
	}
	return result;
}

export function toModelOptions(
	list: { value: string; displayName: string; description: string }[] | null | undefined,
): ModelOption[] {
	return dedupeLatest(
		(list ?? []).map((m) => ({
			value: m.value,
			displayName: m.displayName,
			description: firstSegment(m.description),
		})),
	);
}

function cap(s: string): string {
	return s.charAt(0).toUpperCase() + s.slice(1);
}

const SYNTHETIC_DEFAULT: ModelOption = {
	value: undefined,
	displayName: "Default",
};

const isDefaultRow = (o: ModelOption) =>
	o.value === undefined || o.value === "default";

export function buildModelRows(
	options: ModelOption[],
	effectiveModel: string | undefined,
): ModelRow[] {
	const cliHasDefault = options.some((o) => o.value === "default");
	const rowsToRender = cliHasDefault ? options : [SYNTHETIC_DEFAULT, ...options];

	const effectiveIdentity = parseModelIdentity(effectiveModel);
	const rowIdentities = rowsToRender.map((o) =>
		isDefaultRow(o)
			? null
			: parseOptionIdentity(o.value, o.description, o.displayName),
	);

	let selectedIndex = -1;
	if (effectiveIdentity === null) {
		selectedIndex = rowsToRender.findIndex(isDefaultRow);
	} else {
		const matches = rowIdentities.flatMap((id, i) =>
			identityMatches(effectiveIdentity, id) ? [i] : [],
		);
		const versioned = matches.filter(
			(i) => rowIdentities[i]?.major !== undefined,
		);
		selectedIndex = (versioned.length > 0 ? versioned : matches)[0] ?? -1;
	}

	return rowsToRender.map((o, i) => {
		const identity = rowIdentities[i];
		const versioned = !isDefaultRow(o) && identity?.major !== undefined;
		return {
			key: o.value ?? "__default__",
			dispatchValue: isDefaultRow(o) ? undefined : o.value,
			title: versioned && identity ? cap(identity.family) : o.displayName,
			subtitle: versioned
				? o.displayName
				: isDefaultRow(o)
					? o.description
					: undefined,
			selected: i === selectedIndex,
		};
	});
}
