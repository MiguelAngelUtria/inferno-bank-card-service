const { DynamoDBClient } = require("@aws-sdk/client-dynamodb");
const { DynamoDBDocumentClient, ScanCommand, UpdateCommand } = require("@aws-sdk/lib-dynamodb");

const client = new DynamoDBClient({});
const docClient = DynamoDBDocumentClient.from(client);
const TABLE_NAME = process.env.CARD_TABLE_NAME;

class DynamoDBCardRepository {
  async findCreditCardByUserId(userId) {
    const command = new ScanCommand({
      TableName: TABLE_NAME,
      FilterExpression: "user_id = :uid and #t = :type",
      ExpressionAttributeNames: { "#t": "type" },
      ExpressionAttributeValues: { ":uid": userId, ":type": "CREDIT" },
    });
    const result = await docClient.send(command);
    return result.Items[0];
  }

  async updateStatus(cardId, newStatus) {
    const command = new UpdateCommand({
      TableName: TABLE_NAME,
      Key: { uuid: cardId },
      UpdateExpression: "set #s = :s",
      ExpressionAttributeNames: { "#s": "status" },
      ExpressionAttributeValues: { ":s": newStatus },
      ReturnValues: "UPDATED_NEW",
    });
    return docClient.send(command);
  }
}
module.exports = DynamoDBCardRepository;