// infrastructure/adapters/dynamoDBCardRepository.js
const { DynamoDBClient } = require("@aws-sdk/client-dynamodb");
const { DynamoDBDocumentClient, PutCommand } = require("@aws-sdk/lib-dynamodb");
const CardRepository = require("../../application/ports/cardRepository");

const client = new DynamoDBClient({});
const docClient = DynamoDBDocumentClient.from(client);
const TABLE_NAME = process.env.CARD_TABLE_NAME;

class DynamoDBCardRepository extends CardRepository {
  async save(card) {
    const command = new PutCommand({
      TableName: TABLE_NAME,
      Item: { ...card },
    });

    await docClient.send(command);
    return card;
  }
}

module.exports = DynamoDBCardRepository;