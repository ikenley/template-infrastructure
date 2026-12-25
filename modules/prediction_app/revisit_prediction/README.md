#

Lambda function which emails the reminder for one Prediction.

When a Prediction is created or edited, the API creates or updates a one-time EventBridge Scheduler schedule for 10:00 UTC on its revisit date. The schedule's input holds everything this function needs from the Prediction, so it never queries (and wakes) the Aurora cluster. Reminders that fail after all retries go to the `revisit-prediction-dlq` SQS queue.

See [prediction-app](https://github.com/ikenley/prediction-app).

Note: Only `./src` is bundled in the lambda function. Everything else is for local debugging.

---

## Local Debugging

```
cd modules/prediction_app/revisit_prediction
cp .env.example .env
npm i
npm run start
```

This sends a real email to the user `TEST_USER_ID`.