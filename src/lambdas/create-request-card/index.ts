import { SQSEvent } from "aws-lambda";
import { v4 as uuidv4 } from "uuid";
import { putItem } from "../../utils/dynamo";

export const handler = async (event: SQSEvent) => {
  try {
    for (const record of event.Records) {
      const body = JSON.parse(record.body);

      const { userId, request } = body;

      // Score solo aplica a CREDIT
      let status = "ACTIVATED";
      let balance = 0;

      if (request === "CREDIT") {
        const score = Math.floor(Math.random() * 101); // 0 - 100
        balance = 100 + (score / 100) * (10000000 - 100);
        status = "PENDING";
      }

      const card = {
        uuid: uuidv4(),
        userId,
        type: request,
        status,
        balance,
        createdAt: new Date().toISOString(),
      };

      await putItem(process.env.CARD_TABLE as string, card);

      console.log("Card created:", card);
    }

    return { statusCode: 200, body: "Cards processed successfully" };
  } catch (err) {
    console.error("Error processing card:", err);
    throw err;
  }
};
