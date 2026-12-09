// Jest runs the unit tests only. They use globals, which Vitest also provides.
// Coverage lists only files under roots, so src is a root.
// ESM mode lets ts-jest use the project's tsconfig as written.
export default {
  testEnvironment: "node",
  roots: ["<rootDir>/src", "<rootDir>/tests/unit"],
  collectCoverageFrom: ["src/**/*.ts"],
  extensionsToTreatAsEsm: [".ts"],
  transform: {
    "^.+\\.ts$": ["ts-jest", { useESM: true }],
  },
};
