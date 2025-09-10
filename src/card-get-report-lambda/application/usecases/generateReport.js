const { Parser } = require("json2csv");

class GenerateReport {
  // 1. Añadimos 'messageBroker' al constructor
  constructor(transactionRepository, storageRepository, messageBroker) {
    this.transactionRepository = transactionRepository;
    this.storageRepository = storageRepository;
    this.messageBroker = messageBroker;
  }

  // 2. La función ahora también recibe el 'email'
  async execute({ cardId, startDate, endDate, email }) {
    // Obtener transacciones
    const transactions = await this.transactionRepository.findByCardIdAndDateRange(cardId, startDate, endDate);
    if (transactions.length === 0) {
      throw new Error("No se encontraron transacciones en el rango de fechas especificado.");
    }

    // Convertir a CSV
    const json2csvParser = new Parser();
    const csv = json2csvParser.parse(transactions);

    // Guardar en S3
    const fileUrl = await this.storageRepository.save(csv);
    
    // 3. Reemplazamos el console.log con el envío real del mensaje
    const notificationMessage = {
        type: "REPORT_ACTIVITY",
        data: {
            email: email, // El email del destinatario que recibimos
            url: fileUrl  // La URL del archivo para la plantilla
        }
    };
    await this.messageBroker.sendMessage(notificationMessage);

    return { fileUrl, transactionCount: transactions.length };
  }
}
module.exports = GenerateReport;