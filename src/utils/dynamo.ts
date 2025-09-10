import { DynamoDBClient } from "@aws-sdk/client-dynamodb";
import { DynamoDBDocumentClient, PutCommand } from "@aws-sdk/lib-dynamodb";

const client = new DynamoDBClient({});
const docClient = DynamoDBDocumentClient.from(client);

export const putItem = async (tableName: string, item: any) => {
  await docClient.send(
    new PutCommand({
      TableName: tableName,
      Item: item,
    })
  );
};
