EchoHealth.Report report = EchoHealth.check();
System.debug(LoggingLevel.ERROR, JSON.serializePretty(report));
Assert.isTrue(report.errors.isEmpty(), String.join(report.errors, '\n'));
