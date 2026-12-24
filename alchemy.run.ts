import * as Cloudflare from "@alchemy.run/cloudflare";
import * as Alchemy from "alchemy";
import { adopt } from "alchemy/AdoptPolicy";
import { retain } from "alchemy/RemovalPolicy";
import * as Config from "effect/Config";
import * as Effect from "effect/Effect";

export default Alchemy.Stack(
	"times-ojoxux",
	{
		providers: Cloudflare.providers(),
		state: Cloudflare.state(),
	},
	Effect.gen(function* () {
		yield* Cloudflare.Access.Organization("ZeroTrust", {
			authDomain: "times-ojoxux.cloudflareaccess.com",
			name: "times-ojoxux",
		});

		const github = yield* Cloudflare.Access.IdentityProvider("GitHub", {
			type: "github",
			name: "GitHub",
			config: {
				clientId: yield* Config.String("ACCESS_GITHUB_CLIENT_ID"),
				clientSecret: yield* Config.Redacted("ACCESS_GITHUB_CLIENT_SECRET"),
			},
		});

		const db = yield* Cloudflare.D1.Database("Db", {
			name: "times-ojoxux",
			migrations: "./migrations",
		}).pipe(adopt(true), retain());

		const worker = yield* Cloudflare.Worker("Worker", {
			name: "times-ojoxux",
			main: "./worker/index.mjs",
			assets: { directory: "./public" },
			compatibility: { date: "2026-09-01" },
			domain: "times.ojoxux.com",
			workersDev: false,
			access: {
				name: "times-ojoxux",
				policies: [
					{
						decision: "allow",
						include: [{ email: "ojoxux@gmail.com" }],
						sessionDuration: "24h",
					},
				],
				allowedIdps: [github.identityProviderId],
				autoRedirectToIdentity: true,
				sessionDuration: "24h",
				previews: false,
			},
			env: {
				DB: db,
				AI: Cloudflare.Workers.AI(),
				YESOD_APPROOT: "https://times.ojoxux.com",
				SESSION_KEY: Config.Redacted("SESSION_KEY"),
				GITHUB_OAUTH_CLIENT_ID: Config.Redacted("GITHUB_OAUTH_CLIENT_ID"),
				GITHUB_OAUTH_CLIENT_SECRET: Config.Redacted("GITHUB_OAUTH_CLIENT_SECRET"),
			},
			observability: {
				enabled: true,
				// GitHub OAuth のコールバックはクエリに code と state を持つので、URL から外す
				redactQueryString: true,
				logs: { enabled: true, invocationLogs: true },
				traces: { enabled: true },
			},
		});

		// deploy.yml がこの versionId を release の issue に書く
		return { url: worker.url, versionId: worker.versionId };
	}),
);
