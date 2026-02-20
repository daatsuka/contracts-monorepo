const { execSync } = require("child_process");
const { writeFileSync } = require("fs");

const output = execSync(
  `docker run -v "$(pwd)":/code vyperlang/vyper:0.2.16 src/veSDT.vy -f abi,bytecode,bytecode_runtime,method_identifiers`,
  { encoding: "utf-8", maxBuffer: 50 * 1024 * 1024 }
);

const lines = output.trimEnd().split("\n");
if (lines.length !== 4) {
  console.error(`Expected 4 lines, got ${lines.length}`);
  process.exit(1);
}

const result = {
  abi: JSON.parse(lines[0]),
  bytecode: { object: lines[1] },
  deployedBytecode: { object: lines[2] },
  methodIdentifiers: JSON.parse(lines[3]),
};

writeFileSync("src/veSDT.json", JSON.stringify(result, null, 2) + "\n");
console.log("Wrote src/veSDT.json");
