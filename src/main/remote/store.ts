import { randomBytes } from "node:crypto";
import * as fs from "node:fs/promises";
import path from "node:path";
import writeFileAtomic from "write-file-atomic";
import { z } from "zod";

const FILE_NAME = "remote_access.json";

const RemoteAccessFileSchema = z.object({
	enabled: z.boolean().catch(false),
	token: z.string().catch(""),
});

export type RemoteAccessFile = z.infer<typeof RemoteAccessFileSchema>;

export interface RemoteAccessStore {
	get(): RemoteAccessFile;
	setEnabled(enabled: boolean): Promise<void>;
	token(): Promise<string>;
	regenerateToken(): Promise<string>;
}

export function generateToken(): string {
	return randomBytes(32).toString("base64url");
}

async function readFile(filePath: string): Promise<RemoteAccessFile> {
	try {
		const raw = JSON.parse(await fs.readFile(filePath, "utf8"));
		const parsed = RemoteAccessFileSchema.safeParse(raw);
		if (parsed.success) return parsed.data;
		console.warn("[remote] ignoring unparseable remote_access.json");
	} catch (err) {
		if ((err as NodeJS.ErrnoException).code !== "ENOENT") {
			console.warn("[remote] could not read remote_access.json:", err);
		}
	}
	return { enabled: false, token: "" };
}

export async function openRemoteAccessStore(
	dataDir: string,
): Promise<RemoteAccessStore> {
	await fs.mkdir(dataDir, { recursive: true });
	const filePath = path.join(dataDir, FILE_NAME);
	let data = await readFile(filePath);
	let writes: Promise<void> = Promise.resolve();

	const persist = (next: RemoteAccessFile): Promise<void> => {
		data = next;
		const snapshot = JSON.stringify(next, null, 2);
		writes = writes
			.catch(() => undefined)
			.then(async () => {
				await writeFileAtomic(filePath, snapshot, { mode: 0o600 });
				await fs.chmod(filePath, 0o600);
			});
		return writes;
	};

	return {
		get: () => ({ ...data }),
		setEnabled: (enabled) => persist({ ...data, enabled }),
		token: async () => {
			if (data.token) return data.token;
			const token = generateToken();
			await persist({ ...data, token });
			return token;
		},
		regenerateToken: async () => {
			const token = generateToken();
			await persist({ ...data, token });
			return token;
		},
	};
}
