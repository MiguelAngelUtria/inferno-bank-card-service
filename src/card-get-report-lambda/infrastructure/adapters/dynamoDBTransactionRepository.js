const { DynamoDBClient } = require("@aws-sdk/client-dynamodb");
const { DynamoDBDocumentClient, QueryCommand } = require("@aws-sdk/lib-dynamodb");

const client = new DynamoDBClient({});
const docClient = DynamoDBDocumentClient.from(client);
const TABLE_NAME = process.env.TRANSACTION_TABLE_NAME;

class DynamoDBTransactionRepository {
  async findByCardIdAndDateRange(cardId, startDate, endDate) {
    const command = new QueryCommand({
      TableName: TABLE_NAME,
      IndexName: "CardIdIndex",
      KeyConditionExpression: "cardId = :cid AND createdAt BETWEEN :start AND :end",
      ExpressionAttributeValues: {
        ":cid": cardId,
        ":start": startDate,
        ":end": endDate,
      },
    });
    const result = await docClient.send(command);
    return result.Items;
  }
}
module.exports = DynamoDBTransactionRepository;