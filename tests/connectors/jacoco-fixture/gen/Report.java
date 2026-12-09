import java.io.File;
import java.io.FileOutputStream;
import org.jacoco.core.analysis.Analyzer;
import org.jacoco.core.analysis.CoverageBuilder;
import org.jacoco.core.tools.ExecFileLoader;
import org.jacoco.report.DirectorySourceFileLocator;
import org.jacoco.report.IReportVisitor;
import org.jacoco.report.xml.XMLFormatter;

// Write a JaCoCo XML report from an exec file, the classes and the sources.
// usage: java Report <jacoco.exec> <classes dir> <src dir> <out.xml>
public final class Report {
    public static void main(String[] a) throws Exception {
        ExecFileLoader loader = new ExecFileLoader();
        loader.load(new File(a[0]));
        CoverageBuilder builder = new CoverageBuilder();
        new Analyzer(loader.getExecutionDataStore(), builder).analyzeAll(new File(a[1]));
        try (FileOutputStream out = new FileOutputStream(a[3])) {
            IReportVisitor v = new XMLFormatter().createVisitor(out);
            v.visitInfo(loader.getSessionInfoStore().getInfos(), loader.getExecutionDataStore().getContents());
            v.visitBundle(builder.getBundle("jacoco-fixture"), new DirectorySourceFileLocator(new File(a[2]), "utf-8", 4));
            v.visitEnd();
        }
    }
}
