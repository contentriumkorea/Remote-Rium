// Internal, self-signed releases only. This verifies the CMS signature, the PE digest,
// the code-signing usage and the pinned local signer. It does not alter platform trust.
import java.io.File;
import java.io.ByteArrayInputStream;
import java.security.MessageDigest;
import java.security.cert.CertificateFactory;
import java.security.cert.X509Certificate;
import java.util.HexFormat;
import net.jsign.Signable;
import net.jsign.DigestAlgorithm;
import net.jsign.bouncycastle.asn1.ASN1Sequence;
import net.jsign.bouncycastle.cms.jcajce.JcaSignerInfoVerifierBuilder;
import net.jsign.bouncycastle.operator.jcajce.JcaDigestCalculatorProviderBuilder;

class VerifySignature {
    static void require(boolean condition,String description) {
        if (!condition) throw new IllegalArgumentException(description);
    }
    public static void main(String[] args) throws Exception {
        try (var image=Signable.of(new File(args[0]))) {
            var signatures=image.getSignatures();
            require(signatures.size()==1,"Expected exactly one Authenticode signature");
            var signed=signatures.get(0);
            var infos=signed.getSignerInfos().getSigners();
            require(infos.size()==1,"Unexpected signers");
            var signer=infos.iterator().next();
            var certs=signed.getCertificates().getMatches(null);
            require(certs.size()==1,"Unexpected certificate count");
            var holder=certs.iterator().next();
            require(signer.getSID().match(holder),"Signer mismatch");
            var encoded=holder.toASN1Structure().getEncoded();
            var fingerprint=HexFormat.of().formatHex(MessageDigest.getInstance("SHA-256").digest(encoded));
            require(fingerprint.equalsIgnoreCase(args[1]),"Different signing identity");
            var cert=(X509Certificate) CertificateFactory.getInstance("X.509").generateCertificate(new ByteArrayInputStream(encoded));
            cert.checkValidity();
            cert.verify(cert.getPublicKey());
            require(cert.getExtendedKeyUsage().contains("1.3.6.1.5.5.7.3.3")&&cert.getKeyUsage()[0],"Certificate usage");
            var builder=new JcaSignerInfoVerifierBuilder(new JcaDigestCalculatorProviderBuilder().build());
            require(signer.verify(builder.build(cert.getPublicKey())),"CMS validation");
            var content=ASN1Sequence.getInstance(signed.getSignedContent().getContent());
            require(content.equals(image.createIndirectData(DigestAlgorithm.SHA256).toASN1Primitive()),"PE content changed");
            System.out.println("OK Authenticode CMS, SHA-256 PE content, internal code-signing identity and validity");
            System.out.println("Internal certificate SHA-256 "+fingerprint);
        }
    }
}
