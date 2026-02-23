#!/usr/bin/env node
/**
 * generate-json-book.js
 *
 * Scans all .sol files in ../src, extracts address and bytes32 constants,
 * and outputs an enriched JSON file with protocol/chain metadata at
 * ../generated/address-book.json.
 *
 * Exclusions are configured via the SKIP array.
 */

const fs = require("node:fs");
const path = require("node:path");

const SRC_DIR = path.resolve(__dirname, "../src");
const OUTPUT_FILE = path.resolve(__dirname, "../generated/address-book.json");
const OUTPUT_DIR = path.dirname(OUTPUT_FILE);

const CHAIN_INFO = {
	ethereum: { id: 1, name: "Ethereum", explorer: "https://etherscan.io/address/" },
	arbitrum: { id: 42161, name: "Arbitrum", explorer: "https://arbiscan.io/address/" },
	optimism: { id: 10, name: "Optimism", explorer: "https://optimistic.etherscan.io/address/" },
	polygon: { id: 137, name: "Polygon", explorer: "https://polygonscan.com/address/" },
	base: { id: 8453, name: "Base", explorer: "https://basescan.org/address/" },
	bnb: { id: 56, name: "BNB", explorer: "https://bscscan.com/address/" },
	linea: { id: 59144, name: "Linea", explorer: "https://lineascan.build/address/" },
	fraxtal: { id: 252, name: "Fraxtal", explorer: "https://fraxscan.com/address/" },
	zksync: { id: 324, name: "zkSync Era", explorer: "https://explorer.zksync.io/address/" },
	sonic: { id: 146, name: "Sonic", explorer: "https://sonicscan.org/address/" },
	etherlink: { id: 42793, name: "Etherlink", explorer: "https://explorer.etherlink.com/address/" },
	taiko: { id: 167000, name: "Taiko", explorer: "https://taikoscan.io/address/" },
};

const PROTOCOL_INFO = {
	sd: { name: "Stake DAO", description: "Core Stake DAO protocol contracts", priority: 1 },
	curve: { name: "Curve", description: "Curve Finance integration contracts", priority: 2 },
	balancer: { name: "Balancer", description: "Balancer integration contracts", priority: 2 },
	pendle: { name: "Pendle", description: "Pendle integration contracts", priority: 2 },
	frax: { name: "Frax", description: "Frax integration contracts", priority: 2 },
	yearn: { name: "Yearn", description: "Yearn integration contracts", priority: 2 },
	fxn: { name: "f(x) Protocol", description: "f(x) Protocol integration contracts", priority: 2 },
	aura: { name: "Aura", description: "Aura integration contracts", priority: 2 },
	blackpool: { name: "Blackpool", description: "Blackpool integration contracts", priority: 2 },
	maverick: { name: "Maverick", description: "Maverick integration contracts", priority: 2 },
	pancakeswap: { name: "PancakeSwap", description: "PancakeSwap integration contracts", priority: 2 },
	resolv: { name: "Resolv", description: "Resolv integration contracts", priority: 2 },
	spectra: { name: "Spectra", description: "Spectra integration contracts", priority: 2 },
	yieldbasis: { name: "Yield Basis", description: "Yield Basis integration contracts", priority: 2 },
	yieldnest: { name: "Yieldnest", description: "Yieldnest integration contracts", priority: 2 },
	zero: { name: "Zero", description: "Zero integration contracts", priority: 2 },
};

/**
 * SKIP: exclusion filters for the address book generation.
 *
 * Each entry is an object with up to four optional fields: { file, chain, library, key }.
 *   - file:    matched against the Solidity filename without extension (e.g. "CurveEthereum")
 *   - chain:   matched against the lowercase chain key derived from the filename (e.g. "ethereum")
 *   - library: matched against the library name inside the file (e.g. "CurveProtocol")
 *   - key:     matched against the constant name inside a library (e.g. "LEGACY_VAULT")
 *
 * Rules:
 *   - A field's value can be an exact string or a RegExp.
 *   - Omitted fields are wildcards: they match everything.
 *   - All provided fields must match for the entry to be skipped (AND logic).
 *   - The first matching filter wins; order does not matter beyond that.
 *
 * Granularity (from broadest to most specific):
 *
 *   Skip all files starting with "External":
 *     { file: /^External/ }
 *
 *   Skip one exact file:
 *     { file: "CommonUniversal" }
 *
 *   Skip an entire chain across all protocols:
 *     { chain: "polygon" }
 *
 *   Skip a chain only for a specific protocol (via file pattern):
 *     { file: /^Curve/, chain: "polygon" }
 *
 *   Skip all libraries ending with "Protocol", in any file:
 *     { library: /Protocol$/ }
 *
 *   Skip a specific library only in one file:
 *     { file: "CurveSonic", library: "CurveLocker" }
 *
 *   Skip a constant everywhere (any file, any library):
 *     { key: "DEPRECATED_VAULT" }
 *
 *   Skip constants matching a pattern in a specific library:
 *     { library: "CurveLocker", key: /^LEGACY_/ }
 *
 *   Skip one exact constant in one exact file:
 *     { file: "CurveEthereum", key: "OLD_STRATEGY" }
 *
 *   Fully qualified (all four fields):
 *     { file: "SDEthereum", chain: "ethereum", library: "Lending", key: "DEPRECATED_ORACLE" }
 */
const SKIP = [
	{ file: /^External/ },
	{ library: /Protocol$/ },
];

/**
 * Tests whether a value matches a pattern (exact string or RegExp).
 * @param {string} value
 * @param {string|RegExp} pattern
 * @returns {boolean}
 */
function matchesPattern(value, pattern) {
	if (pattern instanceof RegExp) return pattern.test(value);
	return value === pattern;
}

/**
 * Returns true if the given context matches any SKIP entry.
 * A filter matches when every provided field matches (AND logic).
 * Omitted fields are wildcards.
 * @param {{ file?: string, chain?: string, library?: string, key?: string }} context
 * @returns {boolean}
 */
function shouldSkip(context) {
	return SKIP.some((filter) => {
		for (const field of ["file", "chain", "library", "key"]) {
			if (filter[field] === undefined) continue;
			if (context[field] === undefined) return false;
			if (!matchesPattern(context[field], filter[field])) return false;
		}
		return true;
	});
}

function capitalize(str) {
	return str.charAt(0).toUpperCase() + str.slice(1);
}

/**
 * Recursively collects all .sol files in a directory.
 * @param {string} dir
 * @returns {string[]}
 */
function getSolidityFiles(dir) {
	let results = [];
	const list = fs.readdirSync(dir);
	for (const file of list) {
		const filePath = path.join(dir, file);
		const stat = fs.statSync(filePath);
		if (stat?.isDirectory()) {
			results = results.concat(getSolidityFiles(filePath));
		} else if (file.endsWith(".sol")) {
			results.push(filePath);
		}
	}
	return results;
}

/**
 * Extracts protocol and network from a Solidity filename.
 * @param {string} filename
 * @returns {{protocol: string, network: string}}
 */
function parseFileName(filename) {
	const base = path.basename(filename, ".sol");
	const parts = base.match(/[A-Z][a-z0-9]*/g);
	if (parts && parts.length >= 2) {
		const network = parts[parts.length - 1];
		const protocol = parts.slice(0, -1).join("");
		return { protocol, network };
	}
	return { protocol: base, network: "" };
}

/**
 * Parses a Solidity file for libraries and their address/bytes32 constants.
 * @param {string} content
 * @returns {Object} { [libraryName]: { [constName]: { type, value } } }
 */
function parseSolidityFile(content) {
	const libraries = {};
	const libRegex = /library\s+(\w+)\s*{([\s\S]*?)}\s*/g;
	let libMatch = libRegex.exec(content);
	while (libMatch !== null) {
		const libName = libMatch[1];
		const libBody = libMatch[2];
		const constRegex = /(address|bytes32)\s+internal\s+constant\s+(\w+)\s*=\s*([^;]+);/g;
		let constMatch = constRegex.exec(libBody);
		const constants = {};
		while (constMatch !== null) {
			constants[constMatch[2]] = {
				type: constMatch[1],
				value: constMatch[3].trim(),
			};
			constMatch = constRegex.exec(libBody);
		}
		libraries[libName] = constants;
		libMatch = libRegex.exec(content);
	}
	return libraries;
}

/**
 * Derives a category name from a library name by stripping the protocol prefix.
 * @param {string} libName
 * @param {string} protocol - PascalCase protocol from filename
 * @returns {string}
 */
function getCategoryName(libName, protocol) {
	if (libName.startsWith(protocol)) {
		return libName.slice(protocol.length).toLowerCase();
	}
	return libName.toLowerCase();
}

const MORPHO_MARKET_ID_RE = /^MARKET_.+_ID$/;

/**
 * Resolves the URL for a constant based on its type, name, and chain.
 * @param {{ name: string, value: string, type: string, chainKey: string }} entry
 * @returns {string|null}
 */
function resolveUrl({ name, value, type, chainKey }) {
	if (!value.startsWith("0x")) return null;

	if (type === "address") {
		const chainInfo = CHAIN_INFO[chainKey];
		if (chainInfo?.explorer) return chainInfo.explorer + value;
		return null;
	}

	if (type === "bytes32" && MORPHO_MARKET_ID_RE.test(name)) {
		return `https://app.morpho.org/${chainKey}/market/${value}`;
	}

	return null;
}

function main() {
	try {
		const files = getSolidityFiles(SRC_DIR);
		const protocols = {};
		let totalContracts = 0;

		for (const file of files) {
			const basename = path.basename(file, ".sol");

			const { protocol, network } = parseFileName(file);
			const protocolKey = protocol.toLowerCase();
			const chainKey = network.toLowerCase();

			if (!chainKey) continue;

			if (shouldSkip({ file: basename, chain: chainKey })) continue;

			const content = fs.readFileSync(file, "utf8");
			const libraries = parseSolidityFile(content);

			// Initialize protocol entry
			if (!protocols[protocolKey]) {
				const info = PROTOCOL_INFO[protocolKey] || {
					name: capitalize(protocolKey),
					description: "",
					priority: 99,
				};
				protocols[protocolKey] = {
					name: info.name,
					description: info.description,
					priority: info.priority,
					key: protocolKey,
					chains: {},
				};
			}

			// Initialize chain entry
			if (!protocols[protocolKey].chains[chainKey]) {
				const chainInfo = CHAIN_INFO[chainKey] || {
					name: capitalize(chainKey),
					explorer: "",
				};
				protocols[protocolKey].chains[chainKey] = {
					key: chainInfo.id !== undefined ? `${protocolKey}-${chainInfo.id}` : `${protocolKey}-${chainKey}`,
					...(chainInfo.id !== undefined && { id: chainInfo.id }),
					name: chainInfo.name,
					explorer: chainInfo.explorer,
					contracts: [],
				};
			}

			const chain = protocols[protocolKey].chains[chainKey];

			for (const [libName, constants] of Object.entries(libraries)) {
				if (shouldSkip({ file: basename, chain: chainKey, library: libName })) continue;

				const category = getCategoryName(libName, protocol);

				for (const [name, { type, value }] of Object.entries(constants)) {
					if (shouldSkip({ file: basename, chain: chainKey, library: libName, key: name })) continue;

					chain.contracts.push({
						name,
						address: value,
						category,
						url: resolveUrl({ name, value, type, chainKey }),
					});
					totalContracts++;
				}
			}
		}

		if (!fs.existsSync(OUTPUT_DIR)) {
			fs.mkdirSync(OUTPUT_DIR, { recursive: true });
		}

		const result = {
			protocols,
			lastUpdated: new Date().toISOString(),
			totalContracts,
		};

		fs.writeFileSync(OUTPUT_FILE, JSON.stringify(result, null, 2));
		console.log(`Address book written to ${OUTPUT_FILE} (${totalContracts} contracts)`);
	} catch (err) {
		console.error("\n[ERROR]", err.message);
		if (err.stack) {
			console.error(err.stack);
		}
		process.exit(1);
	}
}

main();
