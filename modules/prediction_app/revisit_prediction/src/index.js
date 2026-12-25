const { SESClient, SendEmailCommand } = require("@aws-sdk/client-ses");
const { DynamoDBClient, GetItemCommand } = require("@aws-sdk/client-dynamodb");

/**
 * Sends the reminder email for one prediction. Invoked by the one-time schedule
 * that prediction-app creates in ReminderScheduler.cs, which sets the event.
 *
 * Errors are thrown so that Lambda retries, then sends the event to the DLQ.
 *
 * @param {{ id: string, name: string, user_id: string }} event
 */
exports.handler = async function (event, context) {
  const { AWS_REGION, SES_EMAIL_ADDRESS, USER_TABLE_NAME } = process.env;
  console.log("revisit-prediction started", { predictionId: event?.id });

  if (!event?.id || !event?.user_id) {
    throw new Error("Invalid event: id and user_id are required");
  }

  const dynamoClient = new DynamoDBClient({ region: AWS_REGION });
  const email = await getUserEmail(dynamoClient, USER_TABLE_NAME, event.user_id);

  const sesClient = new SESClient({ region: AWS_REGION });
  await sendEmail(sesClient, SES_EMAIL_ADDRESS, { ...event, email });

  return context.logStreamName;
};

const getUserEmail = async (dynamoClient, userTableName, userId) => {
  const response = await dynamoClient.send(
    new GetItemCommand({
      TableName: userTableName,
      Key: { id: { S: userId } },
      ProjectionExpression: "id, email",
    })
  );

  const email = response.Item?.email?.S;
  if (!email) {
    throw new Error(`No email found for userId=${userId}`);
  }
  return email;
};

const sendEmail = async (sesClient, sourceEmailAddress, prediction) => {
  const params = {
    Destination: {
      ToAddresses: [prediction.email],
    },
    Message: {
      Body: {
        Html: {
          Charset: "UTF-8",
          Data: `<html><body>It's time to check back in on your prediction about <a href="https://predictions.ikenley.com/p/${prediction.id}">${prediction.name}</a></body></html>`,
        },
        Text: {
          Charset: "UTF-8",
          Data: `It's time to check back in on your prediction about ${prediction.name}: https://predictions.ikenley.com/p/${prediction.id}`,
        },
      },
      Subject: {
        Charset: "UTF-8",
        Data: `Remember when you cared about ${prediction.name}?`,
      },
    },
    Source: sourceEmailAddress,
    ReplyToAddresses: [sourceEmailAddress],
  };

  const response = await sesClient.send(new SendEmailCommand(params));
  console.log("MessageId", response.MessageId);
};
