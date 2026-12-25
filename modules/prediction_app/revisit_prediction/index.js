import dotenv from "dotenv";
dotenv.config();
import { handler } from "./src/index.js";

const context = {};

/** Matches the input that prediction-app gives each schedule */
const event = {
  id: "00000000-0000-0000-0000-000000000000",
  name: "a local test",
  user_id: process.env.TEST_USER_ID,
};

/** Test entrypoint for local debugging. */
await handler(event, context);
