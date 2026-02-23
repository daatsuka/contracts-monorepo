#!/usr/bin/env node
/**
 * generate-md-book.js
 *
 * Reads generated/address-book.json and outputs a human-friendly Markdown file
 * at generated/README.md, structured by protocol, chain, and category.
 * Protocols are sorted by priority then alphabetically.
 * Explorer links come directly from the contract objects.
 */

const fs = require("node:fs");
const path = require("node:path");

const JSON_FILE = path.resolve(__dirname, "../generated/address-book.json");
const MD_FILE = path.resolve(__dirname, "../generated/README.md");
const OUTPUT_DIR = path.dirname(MD_FILE);

function capitalize(str) {
	return str.charAt(0).toUpperCase() + str.slice(1);
}

function formatLink(url) {
	if (!url) return "";
	if (url.includes("morpho.org")) return `[View](${url})`;
	return `[View](${url}#code)`;
}

function formatTable(contracts) {
	if (contracts.length === 0) return "_No addresses defined._\n";

	let md = "| Name | Value | Link |\n|------|-------|------|\n";
	for (const c of contracts) {
		md += `| ${c.name} | \`${c.address}\` | ${formatLink(c.url)} |\n`;
	}
	return `${md}\n`;
}

function main() {
	try {
		if (!fs.existsSync(OUTPUT_DIR))
			fs.mkdirSync(OUTPUT_DIR, { recursive: true });

		const data = JSON.parse(fs.readFileSync(JSON_FILE, "utf8"));
		const protocols = data.protocols;

		// Sort protocols by priority, then alphabetically
		const sortedProtocolKeys = Object.keys(protocols).sort((a, b) => {
			const pa = protocols[a].priority;
			const pb = protocols[b].priority;
			if (pa !== pb) return pa - pb;
			return a.localeCompare(b);
		});

		let md = "";
		md += "# Stake DAO Address Book\n\n";
		md += "> **Auto-generated file. Do not edit manually.**\n";

		// Table of Contents
		md += "\n## Table of Contents\n";
		for (const key of sortedProtocolKeys) {
			const p = protocols[key];
			const anchor = p.name
				.toLowerCase()
				.replace(/[^a-z0-9 ]/g, "")
				.replace(/\s+/g, "-");
			md += `- [${p.name}](#${anchor})\n`;
		}

		// Protocol sections
		for (const key of sortedProtocolKeys) {
			const p = protocols[key];
			md += `\n## ${p.name}\n`;

			const sortedChainKeys = Object.keys(p.chains).sort();

			for (const chainKey of sortedChainKeys) {
				const chain = p.chains[chainKey];
				md += `\n### ${chain.name}\n`;

				// Group contracts by category
				const categories = {};
				for (const c of chain.contracts) {
					if (!categories[c.category]) categories[c.category] = [];
					categories[c.category].push(c);
				}

				const sortedCategories = Object.keys(categories).sort();
				for (const cat of sortedCategories) {
					md += `\n#### ${capitalize(cat)}\n`;
					md += formatTable(categories[cat]);
				}
			}
		}

		fs.writeFileSync(MD_FILE, md);
		console.log(`Markdown address book written to ${MD_FILE}`);
	} catch (err) {
		console.error("\n[ERROR]", err.message);
		if (err.stack) {
			console.error(err.stack);
		}
		process.exit(1);
	}
}

main();
